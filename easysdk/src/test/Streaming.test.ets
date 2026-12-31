import { describe, expect, it } from '@ohos/hypium';
import {
  EventNotification,
  MessagePayload,
  MessageSetting,
  SendOptions,
  WuKongChannelType,
  WuKongConfig,
  WuKongEasySDK
} from '../../Index';
import { HypiumTestHarness } from './TestMockRuntime';

export default function streamingTest() {
  describe('WuKongEasySDKStreamingTest', () => {
    it('custom_event_dispatches_without_sending_recvack', 0, async (done: Function) => {
      const harness = new HypiumTestHarness();
      const sdk = WuKongEasySDK.createInstanceWithRuntime(harness.runtime);
      sdk.init(
        WuKongConfig.builder()
          .serverUrl('ws://mock.local:5200')
          .uid('reader')
          .token('reader-tok')
          .maxReconnectAttempts(0)
          .build()
      );

      const events: Array<EventNotification> = [];
      sdk.onCustomEvent((evt: EventNotification) => {
        events.push(evt);
      });

      const connectP = sdk.connect();
      const ws = harness.latestTransport();
      ws.emitOpen();
      ws.authSuccess();
      await connectP;

      const sendP = sdk.send(
        'room-1',
        WuKongChannelType.GROUP,
        MessagePayload.text(''),
        new SendOptions({
          clientMsgNo: 'reply-1',
          setting: new MessageSetting({ stream: true })
        })
      );
      const sendReq = ws.findLastRequest('send');
      if (sendReq !== null) {
        const resp: Record<string, Object> = {};
        resp['jsonrpc'] = '2.0';
        resp['id'] = sendReq['id'];
        const result: Record<string, Object> = {};
        result['messageId'] = '900';
        result['messageSeq'] = 2;
        result['reasonCode'] = 1;
        resp['result'] = result;
        ws.emitMessage(JSON.stringify(resp));
      }
      await sendP;

      const sentBefore = ws.sentFrames.length;
      const notif: Record<string, Object> = {};
      notif['jsonrpc'] = '2.0';
      notif['method'] = 'event';
      const params: Record<string, Object> = {};
      params['id'] = 'ev-1';
      params['type'] = 'stream.delta';
      params['timestamp'] = 1001;
      params['data'] = '{"delta":"你好🙂"}';
      notif['params'] = params;
      ws.emitMessage(JSON.stringify(notif));

      expect(events.length).assertEqual(1);
      expect(events[0].dataAsRecord()?.['delta']).assertEqual('你好🙂');
      expect(ws.sentFrames.length).assertEqual(sentBefore);

      sdk.destroy();
      done();
    });
  });
}
