import { afterEach, describe, expect, it, vi } from 'vitest';
import {
  DisconnectInfo,
  MessagePayload,
  ReconnectingInfo,
  SendResult,
  WuKongAuthenticationError,
  WuKongBackpressureError,
  WuKongChannelType,
  WuKongConfig,
  WuKongConfigurationError,
  WuKongConnectionTimeoutError,
  WuKongEasySDK,
  WuKongError,
  WuKongErrorCode,
  WuKongReasonCode
} from '@wukongim/easysdk';
import { MockPlatformHarness } from '../mock-platform-adapter';

afterEach(() => {
  vi.useRealTimers();
});

function createSdk(harness: MockPlatformHarness, overrides?: {
  connectionTimeoutMs?: number;
  requestTimeoutMs?: number;
  pingIntervalMs?: number;
  pongTimeoutMs?: number;
  maxReconnectAttempts?: number;
  initialReconnectDelayMs?: number;
  maxInFlight?: number;
}) {
  const sdk = WuKongEasySDK.createInstanceWithRuntime(harness.runtime);
  sdk.init(
    new WuKongConfig({
      serverUrl: 'ws://mock.local:5200',
      uid: 'alice',
      token: 'good-token',
      connectionTimeoutMs: overrides?.connectionTimeoutMs ?? 5000,
      requestTimeoutMs: overrides?.requestTimeoutMs ?? 5000,
      pingIntervalMs: overrides?.pingIntervalMs ?? 25000,
      pongTimeoutMs: overrides?.pongTimeoutMs ?? 10000,
      maxReconnectAttempts: overrides?.maxReconnectAttempts ?? 3,
      initialReconnectDelayMs: overrides?.initialReconnectDelayMs ?? 1000,
      maxInFlight: overrides?.maxInFlight ?? 256,
      debugLogging: false
    })
  );
  return sdk;
}

describe('WuKongEasySDK lifecycle, generation fence, heartbeat & reconnection', () => {
  it('enforces single init per instance and isolates independent createInstance peers', () => {
    const h1 = new MockPlatformHarness();
    const h2 = new MockPlatformHarness();
    const peerA = createSdk(h1);
    const peerB = createSdk(h2);

    expect(peerA).not.toBe(peerB);
    expect(() => peerA.init(peerA.getConfig()!)).toThrow(WuKongConfigurationError);

    peerA.destroy();
    expect(peerB.isInitialized()).toBe(true);
    peerB.destroy();
  });

  it('settles handshake error without close event and ignores stale socket callbacks (generation fence)', async () => {
    vi.useFakeTimers();
    const harness = new MockPlatformHarness(0);
    const sdk = createSdk(harness, { maxReconnectAttempts: 2, initialReconnectDelayMs: 500 });

    const disconnects: Array<DisconnectInfo> = [];
    sdk.onDisconnect((d: DisconnectInfo) => disconnects.push(d));

    // 1. Connect successfully on generation 1.
    const p1 = sdk.connect();
    const ws1 = harness.latestTransport();
    ws1.simulateOpen();
    ws1.simulateAuthSuccess(7);
    await p1;
    expect(sdk.isConnected()).toBe(true);

    // 2. Drop ws1 unexpectedly -> schedules reconnect attempt 1.
    ws1.simulateClose(1006, 'dropped');
    expect(disconnects.length).toBe(1);

    // Late error/close from retired ws1 must be ignored.
    ws1.simulateError('late ghost error');
    ws1.simulateClose(1006, 'late ghost close');
    expect(disconnects.length).toBe(1);

    // 3. Reconnect attempt 1 fires at 500ms; simulate handshake error WITHOUT close event.
    await vi.advanceTimersByTimeAsync(500);
    const ws2 = harness.latestTransport();
    expect(ws2).not.toBe(ws1);
    ws2.simulateError('TCP reset during HTTP upgrade');

    // Attempt 1 failed -> attempt 2 must still be scheduled at 1000ms.
    await vi.advanceTimersByTimeAsync(1000);
    const ws3 = harness.latestTransport();
    expect(ws3).not.toBe(ws2);
    ws3.simulateOpen();
    ws3.simulateAuthSuccess(8);
    await vi.waitFor(() => expect(sdk.isConnected()).toBe(true));

    // Late close from ws2 must NOT affect ws3.
    ws2.simulateClose(1006, 'delayed ws2 close');
    expect(sdk.isConnected()).toBe(true);

    sdk.destroy();
  });

  it('times out hanging WebSocket handshakes within connectionTimeoutMs', async () => {
    vi.useFakeTimers();
    const harness = new MockPlatformHarness(0);
    const sdk = createSdk(harness, { connectionTimeoutMs: 2000, maxReconnectAttempts: 0 });

    const connectPromise = sdk.connect();
    const assertion = expect(connectPromise).rejects.toBeInstanceOf(WuKongConnectionTimeoutError);
    vi.advanceTimersByTime(2000);
    await assertion;
    expect(sdk.isConnected()).toBe(false);
    sdk.destroy();
  });

  it('closes with private status code 4000 on pong timeout and triggers reconnect', async () => {
    vi.useFakeTimers();
    const harness = new MockPlatformHarness(0);
    const sdk = createSdk(harness, {
      pingIntervalMs: 1000,
      pongTimeoutMs: 500,
      maxReconnectAttempts: 2,
      initialReconnectDelayMs: 200
    });

    const errors: Array<WuKongError> = [];
    const disconnects: Array<DisconnectInfo> = [];
    const reconnects: Array<ReconnectingInfo> = [];
    sdk.onError((e: WuKongError) => errors.push(e));
    sdk.onDisconnect((d: DisconnectInfo) => disconnects.push(d));
    sdk.onReconnecting((r: ReconnectingInfo) => reconnects.push(r));

    const p = sdk.connect();
    const ws1 = harness.latestTransport();
    ws1.simulateOpen();
    ws1.simulateAuthSuccess();
    await p;

    // Trigger ping at 1000ms, let pong expire at +500ms.
    vi.advanceTimersByTime(1000);
    expect(ws1.findLastSent('ping')).toBeDefined();
    vi.advanceTimersByTime(500);

    await vi.waitFor(() => expect(disconnects.length).toBe(1));
    expect(disconnects[0].code).toBe(4000);
    expect(ws1.closedWith?.code).toBe(4000);
    expect(errors.some((e) => e.code === WuKongErrorCode.CONNECTION_TIMEOUT)).toBe(true);
    expect(reconnects.length).toBe(1);

    sdk.destroy();
  });

  it('does not reconnect on manual disconnect, auth failure, or server CONNECT_KICK (12)', async () => {
    vi.useFakeTimers();

    // Case A: Auth failure
    const hAuth = new MockPlatformHarness(0);
    const sdkAuth = createSdk(hAuth, { maxReconnectAttempts: 3, initialReconnectDelayMs: 100 });
    const authPromise = sdkAuth.connect();
    const wsAuth = hAuth.latestTransport();
    wsAuth.simulateOpen();
    const req = wsAuth.findLastSent('connect')!;
    wsAuth.simulateMessage(JSON.stringify({ jsonrpc: '2.0', id: req['id'], error: { code: 2, message: 'ReasonAuthFail' } }));
    await expect(authPromise).rejects.toBeInstanceOf(WuKongAuthenticationError);
    vi.advanceTimersByTime(5000);
    expect(hAuth.transports.length).toBe(1);
    sdkAuth.destroy();

    // Case B: Server kick (reasonCode = 12)
    const hKick = new MockPlatformHarness(0);
    const sdkKick = createSdk(hKick, { maxReconnectAttempts: 3, initialReconnectDelayMs: 100 });
    const kickDisconnects: Array<DisconnectInfo> = [];
    sdkKick.onDisconnect((d: DisconnectInfo) => kickDisconnects.push(d));
    const pKick = sdkKick.connect();
    const wsKick = hKick.latestTransport();
    wsKick.simulateOpen();
    wsKick.simulateAuthSuccess();
    await pKick;

    wsKick.simulateMessage(
      JSON.stringify({
        jsonrpc: '2.0',
        method: 'disconnect',
        params: { reasonCode: WuKongReasonCode.CONNECT_KICK, reason: 'Kicked by another device' }
      })
    );
    expect(kickDisconnects.length).toBe(1);
    expect(kickDisconnects[0].reasonCode).toBe(WuKongReasonCode.CONNECT_KICK);
    vi.advanceTimersByTime(5000);
    expect(hKick.transports.length).toBe(1);
    sdkKick.destroy();

    // Case C: Manual disconnect emits exactly once and never reconnects
    const hManual = new MockPlatformHarness(0);
    const sdkManual = createSdk(hManual, { maxReconnectAttempts: 3, initialReconnectDelayMs: 100 });
    const manualDisconnects: Array<DisconnectInfo> = [];
    sdkManual.onDisconnect((d: DisconnectInfo) => manualDisconnects.push(d));
    const pManual = sdkManual.connect();
    const wsManual = hManual.latestTransport();
    wsManual.simulateOpen();
    wsManual.simulateAuthSuccess();
    await pManual;

    sdkManual.disconnect();
    sdkManual.disconnect(); // Second disconnect is a no-op
    expect(manualDisconnects.length).toBe(1);
    expect(manualDisconnects[0].code).toBe(1000);
    expect(manualDisconnects[0].isManual).toBe(true);
    vi.advanceTimersByTime(5000);
    expect(hManual.transports.length).toBe(1);
    sdkManual.destroy();
  });

  it('enforces maxInFlight backpressure limit', async () => {
    const harness = new MockPlatformHarness(0);
    const sdk = createSdk(harness, { maxInFlight: 1, maxReconnectAttempts: 0 });
    const p = sdk.connect();
    const ws = harness.latestTransport();
    ws.simulateOpen();
    ws.simulateAuthSuccess();
    await p;

    const first = sdk.send('bob', WuKongChannelType.PERSON, MessagePayload.text('one'));
    await expect(sdk.send('bob', WuKongChannelType.PERSON, MessagePayload.text('two'))).rejects.toBeInstanceOf(
      WuKongBackpressureError
    );

    const req = ws.findLastSent('send')!;
    ws.simulateMessage(
      JSON.stringify({ jsonrpc: '2.0', id: req['id'], result: { messageId: '1', messageSeq: 1, reasonCode: 1 } })
    );
    await first;
    sdk.destroy();
  });

  it('continues backoff reconnection after transient auth timeout/SYSTEM_BUSY, avoids spurious DISCONNECT on failed dial, and emits onSendAck on send response', async () => {
    vi.useFakeTimers();
    const harness = new MockPlatformHarness(0);
    const sdk = createSdk(harness, {
      connectionTimeoutMs: 500,
      maxReconnectAttempts: 3,
      initialReconnectDelayMs: 200
    });

    const disconnects: Array<DisconnectInfo> = [];
    const sendAcks: Array<SendResult> = [];
    sdk.onDisconnect((d: DisconnectInfo) => disconnects.push(d));
    sdk.onSendAck((ack: SendResult) => sendAcks.push(ack));

    // 1. Initial connection fails -> must NOT fire DISCONNECT.
    const failedDial = sdk.connect();
    const ws0 = harness.latestTransport();
    ws0.simulateError('initial dial error');
    await expect(failedDial).rejects.toThrow();
    expect(disconnects.length).toBe(0);

    // 2. Establish session and verify onSendAck fires on JSON-RPC send response.
    const p1 = sdk.connect();
    const ws1 = harness.latestTransport();
    ws1.simulateOpen();
    ws1.simulateAuthSuccess(1);
    await p1;

    const sendP = sdk.send('bob', WuKongChannelType.PERSON, MessagePayload.text('ack-check'));
    const sendReq = ws1.findLastSent('send')!;
    ws1.simulateMessage(
      JSON.stringify({ jsonrpc: '2.0', id: sendReq['id'], result: { messageId: '88', messageSeq: 3, reasonCode: 1 } })
    );
    await sendP;
    expect(sendAcks.length).toBe(1);
    expect(sendAcks[0].messageId).toBe('88');

    // 3. Drop session -> fires DISCONNECT once and starts reconnect cycle.
    ws1.simulateClose(1006, 'lost');
    expect(disconnects.length).toBe(1);

    // Attempt 1 (200ms): WebSocket opens, server replies transient SYSTEM_BUSY (30).
    await vi.advanceTimersByTimeAsync(200);
    const ws2 = harness.latestTransport();
    ws2.simulateOpen();
    const connReq2 = ws2.findLastSent('connect')!;
    ws2.simulateMessage(
      JSON.stringify({ jsonrpc: '2.0', id: connReq2['id'], error: { code: WuKongReasonCode.SYSTEM_BUSY, message: 'ReasonSystemBusy' } })
    );
    await Promise.resolve();
    expect(disconnects.length).toBe(1); // Failed reconnect must not emit another DISCONNECT.

    // Attempt 2 (400ms): WebSocket opens, connect RPC times out after 500ms -> still transient!
    await vi.advanceTimersByTimeAsync(400);
    const ws3 = harness.latestTransport();
    expect(ws3).not.toBe(ws2);
    ws3.simulateOpen();
    await vi.advanceTimersByTimeAsync(500);

    // Attempt 3 (800ms): succeeds!
    await vi.advanceTimersByTimeAsync(800);
    const ws4 = harness.latestTransport();
    expect(ws4).not.toBe(ws3);
    ws4.simulateOpen();
    ws4.simulateAuthSuccess(2);
    await vi.waitFor(() => expect(sdk.isConnected()).toBe(true));

    sdk.destroy();
  });

  it('prevents reconnect timer from overwriting a re-entrant connect() inside onDisconnect, preserves jitter at cap, and clears config on destroy', async () => {
    vi.useFakeTimers();

    // Part A: Re-entrant connect() inside onDisconnect must not be clobbered by auto-reconnect.
    const hReenter = new MockPlatformHarness(0);
    const sdkReenter = createSdk(hReenter, {
      maxReconnectAttempts: 3,
      initialReconnectDelayMs: 200
    });
    const reconnectingCalls: Array<ReconnectingInfo> = [];
    sdkReenter.onReconnecting((info: ReconnectingInfo) => reconnectingCalls.push(info));

    let reentrantPromise: Promise<void> | null = null;
    sdkReenter.onDisconnect(() => {
      if (reentrantPromise === null) {
        reentrantPromise = sdkReenter.connect();
      }
    });

    const pInit = sdkReenter.connect();
    const ws1 = hReenter.latestTransport();
    ws1.simulateOpen();
    ws1.simulateAuthSuccess(1);
    await pInit;

    // Trigger drop -> onDisconnect synchronously starts ws2.
    ws1.simulateClose(1006, 'network flap');
    expect(hReenter.transports.length).toBe(2);
    expect(reconnectingCalls.length).toBe(0);

    const ws2 = hReenter.latestTransport();
    ws2.simulateOpen();
    ws2.simulateAuthSuccess(2);
    await reentrantPromise!;
    expect(sdkReenter.isConnected()).toBe(true);

    // Advancing timers past reconnect delay must NOT spawn a 3rd transport or close ws2.
    await vi.advanceTimersByTimeAsync(2000);
    expect(hReenter.transports.length).toBe(2);
    expect(sdkReenter.isConnected()).toBe(true);

    // Part B: destroy() clears retained config (token/uid/serverUrl).
    expect(sdkReenter.getConfig()).not.toBeNull();
    sdkReenter.destroy();
    expect(sdkReenter.getConfig()).toBeNull();

    // Part C: Jitter stays > 0 even when baseDelay hits maxReconnectDelayMs cap.
    const hJitter = new MockPlatformHarness(1.0); // random() = 1.0 -> full +25% jitter
    const sdkJitter = WuKongEasySDK.createInstanceWithRuntime(hJitter.runtime);
    sdkJitter.init(
      new WuKongConfig({
        serverUrl: 'ws://mock.local:5200',
        uid: 'alice',
        token: 'good-token',
        maxReconnectAttempts: 2,
        initialReconnectDelayMs: 1000,
        maxReconnectDelayMs: 1000
      })
    );
    const jitterDelays: Array<number> = [];
    sdkJitter.onReconnecting((info: ReconnectingInfo) => jitterDelays.push(info.delay));

    const pJ = sdkJitter.connect();
    const wsJ = hJitter.latestTransport();
    wsJ.simulateOpen();
    wsJ.simulateAuthSuccess(1);
    await pJ;

    wsJ.simulateClose(1006, 'drop');
    expect(jitterDelays.length).toBe(1);
    expect(jitterDelays[0]).toBe(1250);
    sdkJitter.destroy();
  });
});
