import { WuKongChannelType } from './enums/WuKongChannelType';
import { WuKongEvent } from './enums/WuKongEvent';
import { WuKongConfigurationError, WuKongNotConnectedError } from './errors/WuKongError';
import { EventManager } from './internal/EventManager';
import { createHarmonyPlatformRuntime } from './internal/platform/HarmonyPlatformAdapter';
import { PlatformRuntime } from './internal/platform/PlatformAdapter';
import { WuKongClient } from './internal/WuKongClient';
import { WuKongLogger } from './internal/WuKongLogger';
import {
  ConnectListener,
  CustomEventListener,
  DisconnectListener,
  ErrorListener,
  EventListenerToken,
  MessageListener,
  ReconnectingListener,
  SendAckListener
} from './listener/EventListener';
import { WKPayloadInput } from './models/MessagePayload';
import { SendOptions } from './models/SendOptions';
import { SendResult } from './models/SendResult';
import { WuKongConfig } from './WuKongConfig';

/**
 * WuKongEasySDK for HarmonyOS NEXT (API 12+).
 *
 * Provides lightweight WebSocket JSON-RPC 2.0 real-time messaging, automatic heartbeat
 * and bounded reconnection, stream base-message sending (`SendOptions`), and online
 * `CustomEvent` delivery.
 *
 * Use `WuKongEasySDK.getInstance()` for a shared process-wide instance, or
 * `WuKongEasySDK.createInstance()` for independently owned peers.
 */
export class WuKongEasySDK {
  private static sharedInstance: WuKongEasySDK | null = null;

  private readonly runtimeFactory: () => PlatformRuntime;
  private logger: WuKongLogger | null = null;
  private eventManager: EventManager | null = null;
  private client: WuKongClient | null = null;
  private config: WuKongConfig | null = null;
  private initialized: boolean = false;
  private destroyed: boolean = false;

  private constructor(runtimeFactory: () => PlatformRuntime) {
    this.runtimeFactory = runtimeFactory;
  }

  /**
   * Returns the process-wide shared SDK instance.
   */
  public static getInstance(): WuKongEasySDK {
    if (WuKongEasySDK.sharedInstance === null) {
      WuKongEasySDK.sharedInstance = new WuKongEasySDK(createHarmonyPlatformRuntime);
    }
    return WuKongEasySDK.sharedInstance;
  }

  /**
   * Creates an independently owned SDK peer with isolated connection and listeners.
   */
  public static createInstance(): WuKongEasySDK {
    return new WuKongEasySDK(createHarmonyPlatformRuntime);
  }

  /**
   * Creates an instance backed by a custom `PlatformRuntime` (for unit tests and non-device runners).
   */
  public static createInstanceWithRuntime(runtime: PlatformRuntime): WuKongEasySDK {
    return new WuKongEasySDK(() => runtime);
  }

  /**
   * Initializes this SDK instance with immutable credentials and connection limits.
   * Each instance may be initialized only once; create a new peer via `createInstance()`
   * when rotating credentials or switching accounts.
   */
  public init(config: WuKongConfig): void {
    if (this.destroyed) {
      throw new WuKongConfigurationError('SDK instance has been destroyed. Create a new instance.');
    }
    if (this.initialized) {
      if (this.config !== null && !this.config.equals(config)) {
        throw new WuKongConfigurationError(
          'SDK is already initialized with a different identity or configuration. Create a new instance with WuKongEasySDK.createInstance().'
        );
      }
      throw new WuKongConfigurationError(
        'SDK is already initialized. Create a new instance with WuKongEasySDK.createInstance() to change identity or configuration.'
      );
    }

    const runtime = this.runtimeFactory();
    const logger = new WuKongLogger(config.debugLogging, runtime.logSink);
    const eventManager = new EventManager(logger);
    const client = new WuKongClient(config, eventManager, logger, runtime);

    this.logger = logger;
    this.eventManager = eventManager;
    this.client = client;
    this.config = config;
    this.initialized = true;

    logger.debug('WuKongEasySDK initialized');
  }

  /**
   * Opens the WebSocket connection and authenticates with WuKongIM.
   */
  public async connect(): Promise<void> {
    const client = this.requireClient();
    await client.connect();
  }

  /**
   * Manually disconnects from the server and cancels automatic reconnection.
   */
  public disconnect(): void {
    if (this.client !== null) {
      this.client.disconnect();
    }
  }

  /**
   * Sends a message to a channel and resolves when the server returns SENDACK.
   */
  public async send(
    channelId: string,
    channelType: WuKongChannelType | number,
    payload: WKPayloadInput,
    options?: SendOptions
  ): Promise<SendResult> {
    const client = this.requireClient();
    if (!client.isConnected()) {
      throw new WuKongNotConnectedError();
    }
    return client.send(channelId, channelType, payload, options);
  }

  /**
   * Registers a listener for successful `connect` authentication (initial and after reconnect).
   */
  public onConnect(listener: ConnectListener): EventListenerToken {
    return this.requireEventManager().onConnect(listener);
  }

  /**
   * Registers a listener for connection disconnect events.
   */
  public onDisconnect(listener: DisconnectListener): EventListenerToken {
    return this.requireEventManager().onDisconnect(listener);
  }

  /**
   * Registers a listener for incoming `recv` messages.
   */
  public onMessage(listener: MessageListener): EventListenerToken {
    return this.requireEventManager().onMessage(listener);
  }

  /**
   * Registers a listener for best-effort online `event` notifications (e.g., AI streaming deltas).
   */
  public onCustomEvent(listener: CustomEventListener): EventListenerToken {
    return this.requireEventManager().onCustomEvent(listener);
  }

  /**
   * Registers a listener for SDK operational, transport, protocol, or server errors.
   */
  public onError(listener: ErrorListener): EventListenerToken {
    return this.requireEventManager().onError(listener);
  }

  /**
   * Registers a listener for `sendack` notifications.
   */
  public onSendAck(listener: SendAckListener): EventListenerToken {
    return this.requireEventManager().onSendAck(listener);
  }

  /**
   * Registers a listener for scheduled automatic reconnection attempts.
   */
  public onReconnecting(listener: ReconnectingListener): EventListenerToken {
    return this.requireEventManager().onReconnecting(listener);
  }

  /**
   * Removes a single previously registered listener using its token.
   */
  public removeListener(token: EventListenerToken): boolean {
    if (this.eventManager === null) {
      return false;
    }
    return this.eventManager.removeListener(token);
  }

  /**
   * Removes all listeners for a specific event, or all listeners across all events if omitted.
   */
  public removeAllListeners(event?: WuKongEvent): number {
    if (this.eventManager === null) {
      return 0;
    }
    return this.eventManager.removeAllListeners(event);
  }

  public isInitialized(): boolean {
    return this.initialized;
  }

  public isConnected(): boolean {
    return this.client !== null && this.client.isConnected();
  }

  public isConnecting(): boolean {
    return this.client !== null && this.client.isConnecting();
  }

  public getConfig(): WuKongConfig | null {
    return this.config;
  }

  public getListenerCount(event: WuKongEvent): number {
    if (this.eventManager === null) {
      return 0;
    }
    return this.eventManager.getListenerCount(event);
  }

  public getTotalListenerCount(): number {
    if (this.eventManager === null) {
      return 0;
    }
    return this.eventManager.getTotalListenerCount();
  }

  /**
   * Removes all listeners and disconnects the underlying client.
   * Call when an independently owned peer is discarded or the user signs out.
   */
  public destroy(): void {
    if (this.logger !== null) {
      this.logger.debug('Destroying WuKongEasySDK instance');
    }
    if (this.eventManager !== null) {
      this.eventManager.removeAllListeners();
    }
    if (this.client !== null) {
      this.client.dispose();
      this.client = null;
    }
    this.eventManager = null;
    this.logger = null;
    this.config = null;
    this.destroyed = true;
    this.initialized = false;
    if (WuKongEasySDK.sharedInstance === this) {
      WuKongEasySDK.sharedInstance = null;
    }
  }

  private requireClient(): WuKongClient {
    if (!this.initialized || this.client === null) {
      throw new WuKongConfigurationError('SDK is not initialized. Call init() first.');
    }
    return this.client;
  }

  private requireEventManager(): EventManager {
    if (!this.initialized || this.eventManager === null) {
      throw new WuKongConfigurationError('SDK is not initialized. Call init() first.');
    }
    return this.eventManager;
  }
}
