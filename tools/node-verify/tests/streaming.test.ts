import { describe, expect, it } from 'vitest';
import {
  EventNotification,
  Message,
  MessagePayload,
  MessageSetting,
  SendOptions,
  WuKongChannelType,
  WuKongConfig,
  WuKongEasySDK,
  WuKongError,
  WuKongErrorCode
} from '@wukongim/easysdk';
import { MockPlatformHarness } from '../mock-platform-adapter';

describe('Streaming protocol & CustomEvent contract', () => {
  it('sends stream base message, decodes JSON-string and object CustomEvents, rejects malformed events, and NEVER sends recvack for events', async () => {
    const harness = new MockPlatformHarness(0);
    const sdk = WuKongEasySDK.createInstanceWithRuntime(harness.runtime);
    sdk.init(
      WuKongConfig.builder()
        .serverUrl('ws://mock.local:5200')
        .uid('reader')
        .token('reader-tok')
        .maxReconnectAttempts(0)
        .debugLogging(false)
        .build()
    );

    const events: Array<EventNotification> = [];
    const messages: Array<Message> = [];
    const errors: Array<WuKongError> = [];

    const t1 = sdk.onCustomEvent((e: EventNotification) => events.push(e));
    const t2 = sdk.onMessage((m: Message) => messages.push(m));
    const t3 = sdk.onError((err: WuKongError) => errors.push(err));

    const connectP = sdk.connect();
    const ws = harness.latestTransport();
    ws.simulateOpen();
    ws.simulateAuthSuccess();
    await connectP;

    // 1. Send stream parent with SendOptions
    const sendP = sdk.send(
      'room-42',
      WuKongChannelType.GROUP,
      MessagePayload.text(''),
      new SendOptions({
        clientMsgNo: 'reply-42',
        setting: new MessageSetting({ stream: true })
      })
    );
    const sendReq = ws.findLastSent('send')!;
    const sendParams = sendReq['params'] as Record<string, Object>;
    expect(sendParams['clientMsgNo']).toBe('reply-42');
    expect((sendParams['setting'] as Record<string, Object>)['stream']).toBe(true);

    ws.simulateMessage(
      JSON.stringify({
        jsonrpc: '2.0',
        id: sendReq['id'],
        result: { messageId: '999', messageSeq: 7, reasonCode: 1 }
      })
    );
    const ack = await sendP;
    expect(ack.messageId).toBe('999');
    expect(ack.messageSeq).toBe(7);

    const sentCountBeforeEvents = ws.sentFrames.length;

    // 2. Object data, JSON-string data, plain-string data, and malformed event (missing timestamp)
    ws.simulateMessage(
      JSON.stringify({
        jsonrpc: '2.0',
        method: 'event',
        params: {
          id: 'e1',
          type: 'stream.delta',
          timestamp: 1001,
          data: { channel_id: 'room-42', delta: '你好🙂' }
        }
      })
    );
    ws.simulateMessage(
      JSON.stringify({
        jsonrpc: '2.0',
        method: 'event',
        params: {
          id: 'e2',
          type: 'stream.delta',
          timestamp: 1002,
          data: JSON.stringify({ channel_id: 'room-42', delta: '世界' })
        }
      })
    );
    ws.simulateMessage(
      JSON.stringify({
        jsonrpc: '2.0',
        method: 'event',
        params: {
          id: 'e3',
          type: 'custom.note',
          timestamp: 1003,
          data: 'plain non-json text'
        }
      })
    );
    ws.simulateMessage(
      JSON.stringify({
        jsonrpc: '2.0',
        method: 'event',
        params: {
          id: 'bad',
          type: 'stream.delta',
          data: {}
        }
      })
    );

    expect(events.map((e) => e.id)).toEqual(['e1', 'e2', 'e3']);
    expect(events[0].dataAsRecord()?.['delta']).toBe('你好🙂');
    expect(events[1].dataAsRecord()?.['delta']).toBe('世界');
    expect(events[2].data).toBe('plain non-json text');
    expect(errors.some((e) => e.code === WuKongErrorCode.PROTOCOL_ERROR)).toBe(true);

    // CRITICAL: Custom events MUST NOT trigger recvack
    expect(ws.sentFrames.length).toBe(sentCountBeforeEvents);

    // 3. Ordinary recv message DOES trigger recvack
    ws.simulateMessage(
      JSON.stringify({
        jsonrpc: '2.0',
        method: 'recv',
        params: {
          header: { redDot: true },
          messageId: '501',
          messageSeq: 8,
          timestamp: 1735600000,
          channelId: 'room-42',
          channelType: 2,
          fromUid: 'agent',
          clientMsgNo: 'reply-42',
          payload: { type: 1, content: '' },
          setting: { stream: true }
        }
      })
    );
    expect(messages.length).toBe(1);
    expect(messages[0].setting?.stream).toBe(true);
    const ackFrame = ws.findLastSent('recvack');
    expect(ackFrame).toBeDefined();
    expect((ackFrame!['params'] as Record<string, Object>)['messageId']).toBe('501');

    expect(sdk.removeListener(t1)).toBe(true);
    expect(sdk.removeListener(t2)).toBe(true);
    expect(sdk.removeListener(t3)).toBe(true);
    sdk.destroy();
  });
});
