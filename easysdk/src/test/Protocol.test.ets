import { describe, expect, it } from '@ohos/hypium';
import {
  Header,
  MessagePayload,
  MessageSetting,
  SendOptions,
  WuKongChannelType,
  WuKongConfig,
  WuKongConfigurationError,
  WuKongDeviceFlag,
  WuKongEasySDK,
  WuKongReasonCode
} from '../../Index';
import { JsonRpcProtocol } from '../main/ets/internal/JsonRpcProtocol';
import { HypiumCodecAdapter } from './TestMockRuntime';

export default function protocolTest() {
  describe('WuKongEasySDKProtocolTest', () => {
    it('config_defaults_and_redaction', 0, () => {
      const cfg = WuKongConfig.builder()
        .serverUrl('wss://im.example.com/ws')
        .uid('secret-uid-123')
        .token('secret-token-xyz')
        .build();
      expect(cfg.deviceFlag).assertEqual(WuKongDeviceFlag.APP);
      expect(cfg.debugLogging).assertFalse();
      const text = cfg.toString();
      expect(text.includes('secret-uid-123')).assertFalse();
      expect(text.includes('secret-token-xyz')).assertFalse();
      expect(text.includes('im.example.com')).assertFalse();
    });

    it('send_encodes_unicode_base64_and_rejects_transient_stream', 0, () => {
      const codec = new HypiumCodecAdapter();
      const protocol = new JsonRpcProtocol(codec);
      const params = protocol.buildSendParams(
        'room-1',
        WuKongChannelType.GROUP,
        MessagePayload.text('你好🙂'),
        new SendOptions({
          clientMsgNo: 'reply-1',
          header: new Header({ redDot: false }),
          setting: new MessageSetting({ stream: true })
        })
      );
      expect(params['clientMsgNo']).assertEqual('reply-1');
      const header = params['header'] as Record<string, Object>;
      expect(header['redDot']).assertFalse();
      const decodedJson = codec.utf8Decode(codec.base64Decode(params['payload'] as string));
      const parsedPayload = JSON.parse(decodedJson) as Record<string, Object>;
      expect(parsedPayload['content']).assertEqual('你好🙂');

      let threw = false;
      try {
        protocol.buildSendParams(
          'room-1',
          WuKongChannelType.GROUP,
          MessagePayload.text(''),
          new SendOptions({
            header: new Header({ noPersist: true }),
            setting: new MessageSetting({ stream: true })
          })
        );
      } catch (err) {
        threw = err instanceof WuKongConfigurationError;
      }
      expect(threw).assertTrue();
    });

    it('custom_event_decodes_json_string_once_and_redacts_toString', 0, () => {
      const codec = new HypiumCodecAdapter();
      const protocol = new JsonRpcProtocol(codec);
      const rawParams: Record<string, Object> = {};
      rawParams['id'] = 'evt-1';
      rawParams['type'] = 'stream.delta';
      rawParams['timestamp'] = 1735600000000;
      rawParams['data'] = '{"channel_id":"room-1","delta":"你好🙂"}';
      const event = protocol.decodeEventNotification(rawParams);
      expect(event.id).assertEqual('evt-1');
      const rec = event.dataAsRecord();
      expect(rec !== null).assertTrue();
      expect(rec !== null ? rec['delta'] : '').assertEqual('你好🙂');
      expect(event.toString().includes('你好')).assertFalse();
      expect(WuKongReasonCode.SUCCESS).assertEqual(1);
      expect(WuKongEasySDK.createInstance() !== WuKongEasySDK.createInstance()).assertTrue();
    });
  });
}
