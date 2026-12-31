import { describe, expect, it } from '@ohos/hypium';
import {
  MessagePayload,
  WuKongChannelType,
  WuKongConfig,
  WuKongEasySDK
} from '../../Index';
import { HypiumTestHarness } from './TestMockRuntime';

export default function loggingSecurityTest() {
  describe('WuKongEasySDKLoggingSecurityTest', () => {
    it('redacts_canaries_in_debug_logs_and_silences_when_disabled', 0, async (done: Function) => {
      const tokenCanary = 'HYPIUM_TOKEN_CANARY_9a1b';
      const payloadCanary = 'HYPIUM_PAYLOAD_CANARY_3c4d';

      const silentHarness = new HypiumTestHarness();
      const silentSdk = WuKongEasySDK.createInstanceWithRuntime(silentHarness.runtime);
      silentSdk.init(
        WuKongConfig.builder()
          .serverUrl('ws://secret.local:5200')
          .uid('secret-uid')
          .token(tokenCanary)
          .debugLogging(false)
          .maxReconnectAttempts(0)
          .build()
      );
      const p1 = silentSdk.connect();
      const ws1 = silentHarness.latestTransport();
      ws1.emitOpen();
      ws1.authSuccess();
      await p1;
      silentSdk.destroy();
      expect(silentHarness.logSink.entries.length).assertEqual(0);

      const debugHarness = new HypiumTestHarness();
      const debugSdk = WuKongEasySDK.createInstanceWithRuntime(debugHarness.runtime);
      debugSdk.init(
        WuKongConfig.builder()
          .serverUrl('ws://secret.local:5200')
          .uid('secret-uid')
          .token(tokenCanary)
          .debugLogging(true)
          .maxReconnectAttempts(0)
          .build()
      );
      const p2 = debugSdk.connect();
      const ws2 = debugHarness.latestTransport();
      ws2.emitOpen();
      ws2.authSuccess();
      await p2;

      const sendP = debugSdk.send('bob', WuKongChannelType.PERSON, MessagePayload.text(payloadCanary));
      const req = ws2.findLastRequest('send');
      if (req !== null) {
        const resp: Record<string, Object> = {};
        resp['jsonrpc'] = '2.0';
        resp['id'] = req['id'];
        const result: Record<string, Object> = {};
        result['messageId'] = '1';
        result['messageSeq'] = 1;
        result['reasonCode'] = 1;
        resp['result'] = result;
        ws2.emitMessage(JSON.stringify(resp));
      }
      await sendP;
      debugSdk.destroy();

      const combined = debugHarness.logSink.entries.join('\n');
      expect(combined.length > 0).assertTrue();
      expect(combined.includes(tokenCanary)).assertFalse();
      expect(combined.includes(payloadCanary)).assertFalse();
      expect(combined.includes('secret-uid')).assertFalse();
      done();
    });
  });
}
