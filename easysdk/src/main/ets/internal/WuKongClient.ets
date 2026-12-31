import { WuKongErrorCode } from '../enums/WuKongErrorCode';
import { WuKongReasonCode } from '../enums/WuKongReasonCode';
import {
  WuKongAuthenticationError,
  WuKongBackpressureError,
  WuKongConnectionTimeoutError,
  WuKongError,
  WuKongMessageTooLargeError,
  WuKongNetworkError,
  WuKongNotConnectedError,
  WuKongProtocolError,
  WuKongServerError
} from '../errors/WuKongError';
import { DisconnectInfo, DisconnectInfoInit } from '../models/DisconnectInfo';
import { Header } from '../models/Header';
import { WKPayloadInput } from '../models/MessagePayload';
import { ReconnectingInfo } from '../models/ReconnectingInfo';
import { SendOptions } from '../models/SendOptions';
import { SendResult } from '../models/SendResult';
import { WuKongConfig } from '../WuKongConfig';
import { EventManager } from './EventManager';
import { JsonRpcProtocol, ParsedEnvelope } from './JsonRpcProtocol';
import { IWebSocketTransport, PlatformRuntime, TransportCloseEvent } from './platform/PlatformAdapter';
import { WuKongLogger } from './WuKongLogger';

const PONG_TIMEOUT_CLOSE_CODE: number = 4000;
const PONG_TIMEOUT_REASON: string = 'Ping timeout';
const MANUAL_CLOSE_CODE: number = 1000;
const MANUAL_CLOSE_REASON: string = 'Client disconnected';
const ABNORMAL_CLOSE_CODE: number = 1006;

enum ClientLifecycleState {
  IDLE = 'idle',
  CONNECTING = 'connecting',
  CONNECTED = 'connected',
  DISPOSED = 'disposed'
}

interface PendingRequest {
  method: string;
  resolve: (value: Object | null | undefined) => void;
  reject: (reason: WuKongError) => void;
  timeoutTimerId: number;
}

interface ConnectWaiter {
  resolve: () => void;
  reject: (reason: WuKongError) => void;
}

function isPermanentAuthReason(reasonCode: number | undefined): boolean {
  return (
    reasonCode === WuKongReasonCode.AUTH_FAIL ||
    reasonCode === WuKongReasonCode.QUERY_TOKEN_ERROR ||
    reasonCode === WuKongReasonCode.CONNECT_KICK ||
    reasonCode === WuKongReasonCode.BAN
  );
}

/**
 * Generation-fenced WebSocket + JSON-RPC 2.0 client state machine.
 * Handles authentication, heartbeat keepalive, bounded in-flight requests, and backoff reconnection.
 */
export class WuKongClient {
  private readonly config: WuKongConfig;
  private readonly eventManager: EventManager;
  private readonly logger: WuKongLogger;
  private readonly runtime: PlatformRuntime;
  private readonly protocol: JsonRpcProtocol;

  /** Active transport for the current generation, or null when disconnected. */
  private transport: IWebSocketTransport | null = null;
  /** Mutually exclusive connection lifecycle state. */
  private state: ClientLifecycleState = ClientLifecycleState.IDLE;
  /** True once the current transport's `open` callback has fired (before or after auth). */
  private transportOpen: boolean = false;
  /** Suppresses automatic reconnection when the caller explicitly disconnected. */
  private manualDisconnect: boolean = false;
  /** True while an automatic backoff reconnection cycle owns retry scheduling. */
  private reconnecting: boolean = false;
  /** Number of reconnect attempts scheduled in the current cycle. */
  private reconnectAttempts: number = 0;

  /** Monotonic generation token fencing all asynchronous transport and timer callbacks. */
  private connectionGeneration: number = 0;

  /** Concurrent `connect()` callers waiting on the active attempt. */
  private connectWaiters: Array<ConnectWaiter> = [];
  /** Full-phase handshake + authentication timeout timer ID. */
  private connectTimeoutTimerId: number | null = null;
  /** Periodic heartbeat interval timer ID. */
  private pingIntervalTimerId: number | null = null;
  /** Scheduled reconnect backoff timer ID. */
  private reconnectTimerId: number | null = null;
  /** Bounded map of in-flight JSON-RPC requests keyed by request ID. */
  private readonly pendingRequests: Map<string, PendingRequest> = new Map<string, PendingRequest>();

  constructor(
    config: WuKongConfig,
    eventManager: EventManager,
    logger: WuKongLogger,
    runtime: PlatformRuntime
  ) {
    this.config = config;
    this.eventManager = eventManager;
    this.logger = logger;
    this.runtime = runtime;
    this.protocol = new JsonRpcProtocol(runtime.codec);
  }

  public isConnected(): boolean {
    return this.state === ClientLifecycleState.CONNECTED;
  }

  public isConnecting(): boolean {
    return this.state === ClientLifecycleState.CONNECTING;
  }

  /**
   * Connects the WebSocket transport and completes JSON-RPC `connect` authentication
   * within `config.connectionTimeoutMs`.
   */
  public connect(): Promise<void> {
    if (this.state === ClientLifecycleState.DISPOSED) {
      return Promise.reject(new WuKongNetworkError('Client has been destroyed'));
    }
    if (this.state === ClientLifecycleState.CONNECTED) {
      this.logger.warn('Connection already established');
      return Promise.resolve();
    }
    if (this.state === ClientLifecycleState.CONNECTING) {
      this.logger.warn('Connection already in progress');
      return new Promise<void>((resolve: () => void, reject: (reason: WuKongError) => void) => {
        const waiter: ConnectWaiter = { resolve: resolve, reject: reject };
        this.connectWaiters.push(waiter);
      });
    }

    // A manual connect supersedes any pending automatic reconnect timer.
    this.manualDisconnect = false;
    this.reconnecting = false;
    this.reconnectAttempts = 0;
    this.cancelReconnectTimer();
    return this.startConnectionAttempt();
  }

  /**
   * Manually closes the active connection and cancels any scheduled reconnection.
   */
  public disconnect(): void {
    this.logger.debug('Manual disconnect initiated');
    const wasConnected = this.state === ClientLifecycleState.CONNECTED;
    this.manualDisconnect = true;
    this.reconnecting = false;
    this.reconnectAttempts = 0;
    this.cancelReconnectTimer();

    const activeTransport = this.transport;
    this.cleanupConnection(new WuKongNetworkError('Manual disconnection'));

    if (activeTransport !== null) {
      try {
        activeTransport.close(MANUAL_CLOSE_CODE, MANUAL_CLOSE_REASON);
      } catch (_err) {
        this.logger.warn('Close call failed during manual disconnect');
      }
      activeTransport.destroy();
    }

    if (wasConnected) {
      const infoInit: DisconnectInfoInit = {
        code: MANUAL_CLOSE_CODE,
        reason: MANUAL_CLOSE_REASON,
        isManual: true
      };
      this.eventManager.emitDisconnect(new DisconnectInfo(infoInit));
    }
  }

  /**
   * Sends a message over the authenticated WebSocket connection and awaits the server SENDACK.
   * Dispatches `onSendAck` upon receiving the correlated JSON-RPC SEND response.
   */
  public async send(
    channelId: string,
    channelType: number,
    payload: WKPayloadInput,
    options?: SendOptions
  ): Promise<SendResult> {
    if (this.state !== ClientLifecycleState.CONNECTED || this.transport === null || !this.transportOpen) {
      throw new WuKongNotConnectedError();
    }

    const params = this.protocol.buildSendParams(channelId, channelType, payload, options);
    const rawResult = await this.sendRequest('send', params, this.config.requestTimeoutMs);
    const sendResult = this.protocol.decodeSendResult(rawResult);
    this.eventManager.emitSendAck(sendResult);
    if (sendResult.reasonCode !== WuKongReasonCode.SUCCESS) {
      throw new WuKongServerError(
        `Server rejected send request (reasonCode=${sendResult.reasonCode})`,
        sendResult.reasonCode
      );
    }
    return sendResult;
  }

  /**
   * Permanently tears down the client, releasing sockets, timers, and pending promises.
   */
  public dispose(): void {
    if (this.state === ClientLifecycleState.DISPOSED) {
      return;
    }
    this.logger.debug('Disposing WuKongClient');
    this.disconnect();
    this.state = ClientLifecycleState.DISPOSED;
  }

  /**
   * Initiates a generation-fenced WebSocket dial and attaches lifecycle callbacks.
   */
  private startConnectionAttempt(): Promise<void> {
    return new Promise<void>((resolve: () => void, reject: (reason: WuKongError) => void) => {
      const waiter: ConnectWaiter = { resolve: resolve, reject: reject };
      this.connectWaiters.push(waiter);
      this.state = ClientLifecycleState.CONNECTING;
      this.transportOpen = false;

      const generation = ++this.connectionGeneration;
      let transport: IWebSocketTransport;
      try {
        transport = this.runtime.webSocketFactory.create();
      } catch (_err) {
        const error = new WuKongNetworkError('Failed to create WebSocket transport');
        this.logger.error('Failed to create WebSocket transport');
        this.cleanupConnection(error);
        this.eventManager.emitError(error);
        return;
      }

      this.transport = transport;
      this.startConnectTimeout(transport, generation);

      transport.onOpen(() => {
        if (!this.isCurrentConnection(transport, generation)) {
          return;
        }
        this.transportOpen = true;
        this.logger.debug('WebSocket connection opened; sending connect handshake');
        this.authenticate(transport, generation);
      });

      transport.onMessage((data: string) => {
        if (!this.isCurrentConnection(transport, generation)) {
          return;
        }
        this.handleIncomingFrame(transport, generation, data);
      });

      transport.onError((_message: string) => {
        if (!this.isCurrentConnection(transport, generation)) {
          return;
        }
        this.logger.error('WebSocket transport error');
        const netError = new WuKongNetworkError('WebSocket transport error');
        this.eventManager.emitError(netError);

        // If the handshake fails before open/auth completes, some transports emit error
        // without a matching close event. Settle immediately through the generation-fenced path.
        if (this.state !== ClientLifecycleState.CONNECTED) {
          this.handleTransportClosed(transport, generation, ABNORMAL_CLOSE_CODE, 'WebSocket transport error', netError);
        }
      });

      transport.onClose((closeEvent: TransportCloseEvent) => {
        if (!this.isCurrentConnection(transport, generation)) {
          return;
        }
        this.handleTransportClosed(transport, generation, closeEvent.code, closeEvent.reason);
      });

      try {
        this.logger.debug('Connecting WebSocket transport');
        transport.connect(this.config.serverUrl);
      } catch (_err) {
        if (!this.isCurrentConnection(transport, generation)) {
          return;
        }
        const error = new WuKongNetworkError('Failed to initiate WebSocket connection');
        this.logger.error('Failed to initiate WebSocket connection');
        this.eventManager.emitError(error);
        this.handleTransportClosed(transport, generation, ABNORMAL_CLOSE_CODE, 'Connection failed', error);
      }
    });
  }

  private startConnectTimeout(transport: IWebSocketTransport, generation: number): void {
    this.clearConnectTimeout();
    this.connectTimeoutTimerId = this.runtime.timer.setTimeout(() => {
      if (!this.isCurrentConnection(transport, generation) || this.state === ClientLifecycleState.CONNECTED) {
        return;
      }
      this.logger.error('Connection handshake timed out');
      const timeoutError = new WuKongConnectionTimeoutError('Connection timed out');
      this.eventManager.emitError(timeoutError);
      this.handleTransportClosed(transport, generation, ABNORMAL_CLOSE_CODE, 'Connection timeout', timeoutError);
    }, this.config.connectionTimeoutMs);
  }

  private clearConnectTimeout(): void {
    if (this.connectTimeoutTimerId !== null) {
      this.runtime.timer.clearTimeout(this.connectTimeoutTimerId);
      this.connectTimeoutTimerId = null;
    }
  }

  /**
   * Sends JSON-RPC `connect` credentials and transitions to the authenticated connected state.
   * Permanent auth rejections abort automatic reconnection; transient failures preserve the retry cycle.
   */
  private authenticate(transport: IWebSocketTransport, generation: number): void {
    const params = this.protocol.buildConnectParams(this.config, this.runtime.timer.now());
    this.sendRequest('connect', params, this.config.connectionTimeoutMs)
      .then((rawResult: Object | null | undefined) => {
        if (!this.isCurrentConnection(transport, generation)) {
          return;
        }
        const connectResult = this.protocol.decodeConnectResult(rawResult);
        if (connectResult.reasonCode !== WuKongReasonCode.SUCCESS) {
          const permanent = isPermanentAuthReason(connectResult.reasonCode);
          const error = permanent
            ? new WuKongAuthenticationError(
                `Authentication rejected (reasonCode=${connectResult.reasonCode})`,
                connectResult.reasonCode
              )
            : new WuKongServerError(
                `Connect rejected temporarily (reasonCode=${connectResult.reasonCode})`,
                connectResult.reasonCode
              );
          this.failHandshake(transport, generation, error, permanent);
          return;
        }

        this.clearConnectTimeout();
        this.state = ClientLifecycleState.CONNECTED;
        this.reconnectAttempts = 0;
        this.reconnecting = false;
        this.logger.debug('Authentication successful');

        this.startPing(transport, generation);
        this.eventManager.emitConnect(connectResult);
        this.resolveConnectWaiters();
      })
      .catch((err: Object) => {
        if (!this.isCurrentConnection(transport, generation)) {
          return;
        }
        if (err instanceof WuKongAuthenticationError) {
          this.failHandshake(transport, generation, err, true);
          return;
        }
        if (err instanceof WuKongServerError) {
          const permanent = isPermanentAuthReason(err.reasonCode);
          const error = permanent
            ? new WuKongAuthenticationError(`Authentication rejected (code=${err.reasonCode ?? -1})`, err.reasonCode)
            : err;
          this.failHandshake(transport, generation, error, permanent);
          return;
        }
        if (err instanceof WuKongConnectionTimeoutError || err instanceof WuKongNetworkError) {
          // Transient timeout or transport loss during reconnect must keep the retry loop alive.
          this.failHandshake(transport, generation, err, false);
          return;
        }
        this.failHandshake(transport, generation, new WuKongAuthenticationError('Authentication failed'), true);
      });
  }

  private failHandshake(
    transport: IWebSocketTransport,
    generation: number,
    error: WuKongError,
    stopReconnecting: boolean
  ): void {
    if (!this.isCurrentConnection(transport, generation)) {
      return;
    }
    this.logger.error(stopReconnecting ? 'Authentication failed permanently' : 'Connect attempt failed transiently');
    if (stopReconnecting) {
      this.reconnecting = false;
      this.reconnectAttempts = 0;
      this.cancelReconnectTimer();
    }
    this.eventManager.emitError(error);

    this.cleanupConnection(error);
    try {
      transport.close(3001, stopReconnecting ? 'Authentication failed' : 'Connect failed');
    } catch (_err) {
      // Ignore close failure on rejected socket.
    }
    transport.destroy();
  }

  private sendRequest(
    method: string,
    params: Record<string, Object>,
    timeoutMs: number
  ): Promise<Object | null | undefined> {
    return new Promise<Object | null | undefined>(
      (resolve: (value: Object | null | undefined) => void, reject: (reason: WuKongError) => void) => {
        if (this.transport === null || !this.transportOpen) {
          reject(new WuKongNotConnectedError());
          return;
        }
        if (method !== 'connect' && method !== 'ping' && this.pendingRequests.size >= this.config.maxInFlight) {
          reject(new WuKongBackpressureError());
          return;
        }

        const requestId = this.runtime.codec.randomUUID();
        const frame = this.protocol.buildRequest(method, params, requestId);
        if (this.protocol.utf8ByteLength(frame) > this.config.maxMessageSize) {
          reject(new WuKongMessageTooLargeError());
          return;
        }

        const diagMethod = WuKongLogger.diagnosticMethod(method);
        const timeoutTimerId = this.runtime.timer.setTimeout(() => {
          this.pendingRequests.delete(requestId);
          reject(new WuKongConnectionTimeoutError(`Request timeout for method ${diagMethod}`));
        }, timeoutMs);

        const pending: PendingRequest = {
          method: method,
          resolve: resolve,
          reject: reject,
          timeoutTimerId: timeoutTimerId
        };
        this.pendingRequests.set(requestId, pending);

        try {
          this.logger.debug(`Sending ${diagMethod} request (id=present)`);
          this.transport.send(frame);
        } catch (_err) {
          this.runtime.timer.clearTimeout(timeoutTimerId);
          this.pendingRequests.delete(requestId);
          this.logger.error(`Failed to send ${diagMethod} request (id=present)`);
          reject(new WuKongNetworkError(`Failed to send ${diagMethod} request`));
        }
      }
    );
  }

  private sendNotification(method: string, params: Record<string, Object>): void {
    if (this.transport === null || !this.transportOpen) {
      this.logger.warn('Cannot send notification while WebSocket is not open');
      return;
    }
    const diagMethod = WuKongLogger.diagnosticMethod(method);
    const frame = this.protocol.buildNotification(method, params);
    try {
      this.logger.debug(`Sending ${diagMethod} notification`);
      this.transport.send(frame);
    } catch (_err) {
      this.logger.error(`Failed to send ${diagMethod} notification`);
      this.eventManager.emitError(new WuKongNetworkError(`Failed to send ${diagMethod} notification`));
    }
  }

  private handleIncomingFrame(transport: IWebSocketTransport, generation: number, rawFrame: string): void {
    if (this.protocol.utf8ByteLength(rawFrame) > this.config.maxMessageSize) {
      this.logger.error('Incoming WebSocket frame exceeded maxMessageSize');
      this.eventManager.emitError(new WuKongMessageTooLargeError('Incoming frame exceeds configured maxMessageSize'));
      return;
    }

    this.logger.debug('Received WebSocket frame');
    let envelope: ParsedEnvelope;
    try {
      envelope = this.protocol.parseEnvelope(rawFrame);
    } catch (_err) {
      this.logger.error('Failed to parse incoming JSON-RPC frame');
      this.eventManager.emitError(new WuKongProtocolError('Failed to parse incoming JSON-RPC frame'));
      return;
    }

    if (envelope.kind === 'response') {
      this.handleResponse(envelope);
      return;
    }
    if (envelope.kind === 'notification') {
      this.handleNotification(transport, generation, envelope);
      return;
    }
    this.logger.warn('Received unsupported JSON-RPC frame shape');
  }

  private handleResponse(envelope: ParsedEnvelope): void {
    if (envelope.id === undefined) {
      return;
    }
    const pending = this.pendingRequests.get(envelope.id);
    if (pending === undefined) {
      this.logger.warn('Received response for unknown request (id=present)');
      return;
    }

    this.runtime.timer.clearTimeout(pending.timeoutTimerId);
    this.pendingRequests.delete(envelope.id);
    const diagMethod = WuKongLogger.diagnosticMethod(pending.method);
    this.logger.debug(`Handled ${diagMethod} response (id=present)`);

    if (envelope.error !== undefined) {
      pending.reject(
        new WuKongServerError(
          `Server rejected ${diagMethod} (code=${envelope.error.code})`,
          envelope.error.code
        )
      );
      return;
    }
    pending.resolve(envelope.result);
  }

  private handleNotification(
    transport: IWebSocketTransport,
    generation: number,
    envelope: ParsedEnvelope
  ): void {
    const method = envelope.method ?? '';
    const diagMethod = WuKongLogger.diagnosticMethod(method);
    this.logger.debug(`Handling notification method=${diagMethod}`);

    switch (method) {
      case 'recv':
        this.handleRecvNotification(envelope.params);
        break;
      case 'event':
        this.handleEventNotification(envelope.params);
        break;
      case 'pong':
        this.handleLegacyPongNotification();
        break;
      case 'sendack':
        this.handleSendAckNotification(envelope.params);
        break;
      case 'disconnect':
        this.handleServerDisconnectNotification(transport, generation, envelope.params);
        break;
      default:
        this.logger.warn('Received unhandled notification method=unknown');
        break;
    }
  }

  private handleRecvNotification(params: Record<string, Object> | undefined): void {
    try {
      const message = this.protocol.decodeRecvMessage(params);
      this.logger.debug(`Dispatching recv message (seq=${message.messageSeq}, channelType=${message.channelType})`);
      this.eventManager.emitMessage(message);
      this.sendRecvAck(message.header, message.messageId, message.messageSeq);
    } catch (_err) {
      this.logger.error('Failed to decode recv notification');
      this.eventManager.emitError(new WuKongProtocolError('Failed to decode recv notification'));
    }
  }

  private handleEventNotification(params: Record<string, Object> | undefined): void {
    try {
      const event = this.protocol.decodeEventNotification(params);
      this.logger.debug('Dispatching custom event notification');
      // Custom events are best-effort online notifications and must NEVER send recvack.
      this.eventManager.emitCustomEvent(event);
    } catch (_err) {
      this.logger.warn('Rejected invalid custom event notification');
      this.eventManager.emitError(new WuKongProtocolError('Invalid event notification'));
    }
  }

  private handleSendAckNotification(params: Record<string, Object> | undefined): void {
    try {
      const result = this.protocol.decodeSendResult(params);
      this.eventManager.emitSendAck(result);
    } catch (_err) {
      this.logger.warn('Failed to decode sendack notification');
    }
  }

  private handleLegacyPongNotification(): void {
    const entries = Array.from(this.pendingRequests.entries());
    for (let i = 0; i < entries.length; i++) {
      const id = entries[i][0];
      const pending = entries[i][1];
      if (pending.method === 'ping') {
        this.runtime.timer.clearTimeout(pending.timeoutTimerId);
        this.pendingRequests.delete(id);
        pending.resolve(null);
      }
    }
  }

  private handleServerDisconnectNotification(
    transport: IWebSocketTransport,
    generation: number,
    params: Record<string, Object> | undefined
  ): void {
    if (!this.isCurrentConnection(transport, generation)) {
      return;
    }
    const info = this.protocol.decodeDisconnectNotification(params);
    const wasConnected = this.state === ClientLifecycleState.CONNECTED;
    const isTerminalKick = isPermanentAuthReason(info.reasonCode);

    this.logger.warn(`Server initiated disconnect (reasonCode=${info.reasonCode ?? -1})`);
    this.cleanupConnection(new WuKongNetworkError('Server initiated disconnect'));
    const postCleanupGeneration = this.connectionGeneration;

    try {
      transport.close(MANUAL_CLOSE_CODE, 'Server disconnected');
    } catch (_err) {
      // Ignore close failure.
    }
    transport.destroy();

    if (wasConnected) {
      this.eventManager.emitDisconnect(info);
    }

    // Re-check lifecycle & generation after emitDisconnect in case a listener re-entered connect()/disconnect()/dispose().
    if (
      wasConnected &&
      !this.manualDisconnect &&
      !isTerminalKick &&
      this.state === ClientLifecycleState.IDLE &&
      this.connectionGeneration === postCleanupGeneration
    ) {
      this.tryReconnect();
    }
  }

  private sendRecvAck(header: Header, messageId: string, messageSeq: number): void {
    const params = this.protocol.buildRecvAckParams(header, messageId, messageSeq);
    this.sendNotification('recvack', params);
  }

  /**
   * Starts periodic JSON-RPC `ping` heartbeats; closes with status 4000 on timeout to trigger reconnect.
   */
  private startPing(transport: IWebSocketTransport, generation: number): void {
    this.stopPing();
    this.pingIntervalTimerId = this.runtime.timer.setInterval(() => {
      if (
        !this.isCurrentConnection(transport, generation) ||
        this.state !== ClientLifecycleState.CONNECTED ||
        !this.transportOpen
      ) {
        this.stopPing();
        return;
      }
      const emptyParams: Record<string, Object> = {};
      this.sendRequest('ping', emptyParams, this.config.pongTimeoutMs)
        .then(() => {
          if (this.isCurrentConnection(transport, generation)) {
            this.logger.debug('Heartbeat pong received');
          }
        })
        .catch(() => {
          if (!this.isCurrentConnection(transport, generation)) {
            return;
          }
          this.logger.error('Heartbeat ping timed out');
          const timeoutError = new WuKongConnectionTimeoutError(PONG_TIMEOUT_REASON);
          this.eventManager.emitError(timeoutError);
          this.handleTransportClosed(
            transport,
            generation,
            PONG_TIMEOUT_CLOSE_CODE,
            PONG_TIMEOUT_REASON,
            timeoutError
          );
        });
    }, this.config.pingIntervalMs);
    this.logger.debug(`Heartbeat interval started (${this.config.pingIntervalMs}ms)`);
  }

  private stopPing(): void {
    if (this.pingIntervalTimerId !== null) {
      this.runtime.timer.clearInterval(this.pingIntervalTimerId);
      this.pingIntervalTimerId = null;
    }
  }

  /**
   * Tears down a closed or failed transport generation. Emits `DISCONNECT` and schedules
   * automatic reconnection only when an established authenticated session was lost.
   */
  private handleTransportClosed(
    transport: IWebSocketTransport,
    generation: number,
    code: number,
    reason: string,
    overrideError?: WuKongError
  ): void {
    if (!this.isCurrentConnection(transport, generation)) {
      return;
    }
    const wasConnected = this.state === ClientLifecycleState.CONNECTED;
    this.logger.debug(`WebSocket connection closed (code=${code}, wasConnected=${wasConnected})`);

    const closeError =
      overrideError !== undefined
        ? overrideError
        : new WuKongNetworkError(`Connection closed (code=${code})`);

    this.cleanupConnection(closeError);
    const postCleanupGeneration = this.connectionGeneration;
    try {
      transport.close(code === PONG_TIMEOUT_CLOSE_CODE ? PONG_TIMEOUT_CLOSE_CODE : MANUAL_CLOSE_CODE, reason);
    } catch (_err) {
      // Socket may already be closed.
    }
    transport.destroy();

    if (wasConnected) {
      const infoInit: DisconnectInfoInit = {
        code: code,
        reason: reason.length > 0 ? reason : 'Connection lost',
        isManual: false
      };
      this.eventManager.emitDisconnect(new DisconnectInfo(infoInit));
    }

    // Re-check lifecycle & generation after emitDisconnect in case a listener re-entered connect()/disconnect()/dispose().
    if (
      wasConnected &&
      !this.manualDisconnect &&
      this.state === ClientLifecycleState.IDLE &&
      this.connectionGeneration === postCleanupGeneration
    ) {
      this.tryReconnect();
    }
  }

  private tryReconnect(): void {
    if (this.reconnecting || this.manualDisconnect || this.state !== ClientLifecycleState.IDLE) {
      return;
    }
    if (this.config.maxReconnectAttempts <= 0) {
      this.logger.debug('Automatic reconnection disabled (maxReconnectAttempts=0)');
      return;
    }
    this.reconnecting = true;
    this.scheduleReconnect();
  }

  private scheduleReconnect(): void {
    if (!this.reconnecting || this.manualDisconnect || this.state !== ClientLifecycleState.IDLE) {
      return;
    }
    if (this.reconnectAttempts >= this.config.maxReconnectAttempts) {
      this.logger.error('Max reconnect attempts reached');
      this.reconnecting = false;
      this.reconnectAttempts = 0;
      this.eventManager.emitError(new WuKongError(WuKongErrorCode.NETWORK_ERROR, 'Maximum reconnect attempts reached'));
      return;
    }

    const baseDelay = Math.min(
      this.config.initialReconnectDelayMs * Math.pow(2, this.reconnectAttempts),
      this.config.maxReconnectDelayMs
    );
    const jitter = Math.round(baseDelay * 0.25 * this.runtime.timer.random());
    const delay = baseDelay + jitter;
    this.reconnectAttempts++;

    this.logger.debug(`Scheduling reconnect attempt=${this.reconnectAttempts} delayMs=${delay}`);
    this.eventManager.emitReconnecting(new ReconnectingInfo(this.reconnectAttempts, delay));

    this.cancelReconnectTimer();
    this.reconnectTimerId = this.runtime.timer.setTimeout(() => {
      this.reconnectTimerId = null;
      if (!this.reconnecting || this.manualDisconnect || this.state !== ClientLifecycleState.IDLE) {
        return;
      }
      this.startConnectionAttempt().catch(() => {
        if (this.reconnecting && !this.manualDisconnect && this.state === ClientLifecycleState.IDLE) {
          this.scheduleReconnect();
        }
      });
    }, delay);
  }

  private cancelReconnectTimer(): void {
    if (this.reconnectTimerId !== null) {
      this.runtime.timer.clearTimeout(this.reconnectTimerId);
      this.reconnectTimerId = null;
    }
  }

  private isCurrentConnection(transport: IWebSocketTransport, generation: number): boolean {
    return this.transport === transport && this.connectionGeneration === generation;
  }

  /**
   * Advances the generation fence and detaches shared state before rejecting waiters
   * so synchronous re-entry inside caller rejection handlers cannot corrupt state.
   */
  private cleanupConnection(error: WuKongError): void {
    this.connectionGeneration++;
    if (this.state !== ClientLifecycleState.DISPOSED) {
      this.state = ClientLifecycleState.IDLE;
    }
    this.transportOpen = false;
    this.transport = null;
    this.clearConnectTimeout();
    this.stopPing();

    const pendingSnapshot = Array.from(this.pendingRequests.values());
    this.pendingRequests.clear();
    for (let i = 0; i < pendingSnapshot.length; i++) {
      const pending = pendingSnapshot[i];
      this.runtime.timer.clearTimeout(pending.timeoutTimerId);
      pending.reject(error);
    }

    const waiters = this.connectWaiters;
    this.connectWaiters = [];
    for (let i = 0; i < waiters.length; i++) {
      waiters[i].reject(error);
    }
  }

  private resolveConnectWaiters(): void {
    const waiters = this.connectWaiters;
    this.connectWaiters = [];
    for (let i = 0; i < waiters.length; i++) {
      waiters[i].resolve();
    }
  }
}
