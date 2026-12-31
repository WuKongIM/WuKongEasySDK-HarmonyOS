import { describe, expect, it } from 'vitest';
import {
  ConnectResult,
  EventNotification,
  Header,
  Message,
  MessagePayload,
  SendOptions,
  SendResult,
  WuKongChannelType,
  WuKongConfig,
  WuKongEasySDK
} from '@wukongim/easysdk';
import { MockPlatformHarness } from '../mock-platform-adapter';

describe('Logging security & public model redaction', () => {
  it('emits zero logs when debugLogging is false and never leaks canaries even when debugLogging is true', async () => {
    const tokenCanary = 'TOKEN_CANARY_8f2a1b4c';
    const uidCanary = 'UID_CANARY_5e9d3a10';
    const urlCanary = 'ws://secret-host-canary.internal:5200';
    const outboundCanary = 'OUTBOUND_CANARY_4a7c9e21';
    const inboundCanary = 'INBOUND_CANARY_7b1d6f08';
    const eventCanary = 'EVENT_CANARY_9c3e5a77';

    for (const debugLogging of [false, true]) {
      const harness = new MockPlatformHarness(0);
      const sdk = WuKongEasySDK.createInstanceWithRuntime(harness.runtime);
      const cfg = WuKongConfig.builder()
        .serverUrl(urlCanary)
        .uid(uidCanary)
        .token(tokenCanary)
        .maxReconnectAttempts(0)
        .debugLogging(debugLogging)
        .build();
      sdk.init(cfg);

      const connectP = sdk.connect();
      const ws = harness.latestTransport();
      ws.simulateOpen();
      const connectReq = ws.findLastSent('connect')!;
      const connectReqId = connectReq['id'] as string;
      ws.simulateAuthSuccess();
      await connectP;

      const sendP = sdk.send('peer-secret', WuKongChannelType.PERSON, MessagePayload.text(outboundCanary));
      const sendReq = ws.findLastSent('send')!;
      const sendReqId = sendReq['id'] as string;
      const wirePayload = (sendReq['params'] as Record<string, Object>)['payload'] as string;
      ws.simulateMessage(
        JSON.stringify({
          jsonrpc: '2.0',
          id: sendReqId,
          result: { messageId: 'm-1', messageSeq: 1, reasonCode: 1 }
        })
      );
      await sendP;

      ws.simulateMessage(
        JSON.stringify({
          jsonrpc: '2.0',
          method: 'recv',
          params: {
            header: {},
            messageId: 'm-2',
            messageSeq: 2,
            timestamp: 1735600000,
            channelId: uidCanary,
            channelType: 1,
            fromUid: 'peer-secret',
            payload: { type: 1, content: inboundCanary }
          }
        })
      );
      ws.simulateMessage(
        JSON.stringify({
          jsonrpc: '2.0',
          method: 'event',
          params: { id: 'ev-1', type: 'stream.delta', timestamp: 1, data: { delta: eventCanary } }
        })
      );
      ws.simulateMessage(`malformed-${outboundCanary}`);
      ws.simulateMessage(JSON.stringify({ id: inboundCanary, result: {} }));
      ws.simulateError(`transport-error-${tokenCanary}`);

      sdk.destroy();

      if (!debugLogging) {
        expect(harness.logs.length).toBe(0);
      } else {
        expect(harness.logs.length).toBeGreaterThan(0);
        const transcript = harness.logs.map((l) => `${l.level}:${l.tag}:${l.message}`).join('\n');
        for (const secret of [
          tokenCanary,
          uidCanary,
          urlCanary,
          outboundCanary,
          wirePayload,
          inboundCanary,
          eventCanary,
          connectReqId,
          sendReqId
        ]) {
          expect(transcript).not.toContain(secret);
        }
      }
    }
  });

  it('redacts sensitive fields in public model toString()', () => {
    const cfg = WuKongConfig.builder()
      .serverUrl('wss://secret.example/ws')
      .uid('secret-uid')
      .token('secret-token')
      .deviceId('secret-dev')
      .build();
    expect(cfg.toString()).not.toContain('secret');

    const conn = new ConnectResult({
      serverKey: 'secret-key',
      salt: 'secret-salt',
      timeDiff: 0,
      reasonCode: 1,
      serverVersion: 6,
      nodeId: 1
    });
    expect(conn.toString()).not.toContain('secret');

    const msg = new Message({
      header: new Header(),
      messageId: 'secret-mid',
      messageSeq: 1,
      timestamp: 1,
      channelId: 'secret-chan',
      channelType: 1,
      fromUid: 'secret-sender',
      payload: { content: 'secret-body' }
    });
    expect(msg.toString()).not.toContain('secret');

    const ev = new EventNotification({
      id: 'secret-eid',
      type: 'secret-type',
      timestamp: 1,
      data: { delta: 'secret-delta' }
    });
    expect(ev.toString()).not.toContain('secret');

    const sendOpts = new SendOptions({ clientMsgNo: 'secret-cmn', topic: 'secret-topic' });
    expect(sendOpts.toString()).not.toContain('secret');

    const sendRes = new SendResult({ messageId: 'secret-mid', messageSeq: 9, reasonCode: 1 });
    expect(sendRes.toString()).not.toContain('secret');
  });
});
