import { describe, expect, it } from '@ohos/hypium';
import {
  DisconnectInfo,
  MessagePayload,
  ReconnectingInfo,
  SendResult,
  WuKongChannelType,
  WuKongConfig,
  WuKongEasySDK,
  WuKongReasonCode
} from '../../Index';
import { HypiumTestHarness } from './TestMockRuntime';

export default function clientLifecycleTest() {
  describe('WuKongEasySDKClientLifecycleTest', () => {
    it('manual_disconnect_emits_once_and_send_emits_sendack', 0, async (done: Function) => {
      const harness = new HypiumTestHarness();
      const sdk = WuKongEasySDK.createInstanceWithRuntime(harness.runtime);
      sdk.init(
        WuKongConfig.builder()
          .serverUrl('ws://mock.local:5200')
          .uid('alice')
          .token('alice-tok')
          .maxReconnectAttempts(0)
          .debugLogging(false)
          .build()
      );

      let disconnectCount = 0;
      let lastAckSeq = 0;
      sdk.onDisconnect((_info: DisconnectInfo) => {
        disconnectCount++;
      });
      sdk.onSendAck((ack: SendResult) => {
        lastAckSeq = ack.messageSeq;
      });

      const connectP = sdk.connect();
      const ws = harness.latestTransport();
      ws.emitOpen();
      ws.authSuccess();
      await connectP;
      expect(sdk.isConnected()).assertTrue();

      const sendP = sdk.send('bob', WuKongChannelType.PERSON, MessagePayload.text('hello'));
      const req = ws.findLastRequest('send');
      expect(req !== null).assertTrue();
      if (req !== null) {
        const resp: Record<string, Object> = {};
        resp['jsonrpc'] = '2.0';
        resp['id'] = req['id'];
        const result: Record<string, Object> = {};
        result['messageId'] = '101';
        result['messageSeq'] = 5;
        result['reasonCode'] = WuKongReasonCode.SUCCESS;
        resp['result'] = result;
        ws.emitMessage(JSON.stringify(resp));
      }
      const ack = await sendP;
      expect(ack.messageSeq).assertEqual(5);
      expect(lastAckSeq).assertEqual(5);

      sdk.disconnect();
      sdk.disconnect();
      expect(disconnectCount).assertEqual(1);
      sdk.destroy();
      expect(sdk.getConfig() === null).assertTrue();
      done();
    });

    it('handshake_failure_does_not_emit_spurious_disconnect', 0, async (done: Function) => {
      const harness = new HypiumTestHarness();
      const sdk = WuKongEasySDK.createInstanceWithRuntime(harness.runtime);
      sdk.init(
        WuKongConfig.builder()
          .serverUrl('ws://mock.local:5200')
          .uid('alice')
          .token('alice-tok')
          .maxReconnectAttempts(0)
          .build()
      );

      let disconnectCount = 0;
      sdk.onDisconnect((_info: DisconnectInfo) => {
        disconnectCount++;
      });

      const connectP = sdk.connect();
      const ws = harness.latestTransport();
      ws.emitError('TCP reset');

      let failed = false;
      try {
        await connectP;
      } catch (_err) {
        failed = true;
      }
      expect(failed).assertTrue();
      expect(disconnectCount).assertEqual(0);
      sdk.destroy();
      done();
    });

    it('pong_timeout_closes_4000_reconnects_and_fences_stale_socket', 0, async (done: Function) => {
      const harness = new HypiumTestHarness();
      const sdk = WuKongEasySDK.createInstanceWithRuntime(harness.runtime);
      sdk.init(
        WuKongConfig.builder()
          .serverUrl('ws://mock.local:5200')
          .uid('alice')
          .token('alice-tok')
          .pingInterval(30)
          .pongTimeout(30)
          .initialReconnectDelay(40)
          .maxReconnectDelay(80)
          .maxReconnectAttempts(2)
          .build()
      );

      let lastDisconnectCode = -1;
      let reconnectCount = 0;
      sdk.onDisconnect((info: DisconnectInfo) => {
        lastDisconnectCode = info.code;
      });
      sdk.onReconnecting((_info: ReconnectingInfo) => {
        reconnectCount++;
      });

      const connectP = sdk.connect();
      const ws1 = harness.latestTransport();
      ws1.emitOpen();
      ws1.authSuccess();
      await connectP;

      // Advance virtual clock through ping (30ms) + pong timeout (30ms) + reconnect delay (40ms).
      await harness.timer.advanceBy(30);
      await harness.timer.advanceBy(30);
      expect(lastDisconnectCode).assertEqual(4000);
      expect(ws1.closedCode).assertEqual(4000);
      expect(reconnectCount).assertEqual(1);

      await harness.timer.advanceBy(40);
      expect(harness.transportCount()).assertEqual(2);

      const ws2 = harness.latestTransport();
      ws2.emitOpen();
      ws2.authSuccess();
      await Promise.resolve();
      await Promise.resolve();
      expect(sdk.isConnected()).assertTrue();

      // Late close on stale ws1 must not disconnect ws2.
      ws1.emitClose(1006, 'stale close');
      expect(sdk.isConnected()).assertTrue();

      sdk.destroy();
      done();
    });
  });
}
