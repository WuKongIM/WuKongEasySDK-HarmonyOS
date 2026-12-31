import { describe, expect, it } from 'vitest';
import {
  AgentRouting,
  Header,
  MessagePayload,
  MessageSetting,
  SendOptions,
  WuKongChannelType,
  WuKongConfig,
  WuKongConfigurationError,
  WuKongDeviceFlag,
  WuKongInvalidChannelError,
  WuKongProtocolError,
  WuKongReasonCode
} from '@wukongim/easysdk';
import { JsonRpcProtocol } from '../../../easysdk/src/main/ets/internal/JsonRpcProtocol.ets';
import { NodeCodecAdapter } from '../node-platform-adapter';

const codec = new NodeCodecAdapter();
const protocol = new JsonRpcProtocol(codec);

describe('WuKongConfig & JsonRpcProtocol', () => {
  it('defaults deviceFlag to APP (0) and debugLogging to false, validating invalid inputs', () => {
    const cfg = WuKongConfig.builder()
      .serverUrl('wss://im.example.com/ws')
      .uid('alice')
      .token('tok-123')
      .build();

    expect(cfg.deviceFlag).toBe(WuKongDeviceFlag.APP);
    expect(cfg.debugLogging).toBe(false);
    expect(cfg.deviceId.startsWith('harmony_')).toBe(true);
    expect(cfg.equals(cfg)).toBe(true);
    const sameDev = WuKongConfig.builder()
      .serverUrl('wss://im.example.com/ws')
      .uid('alice')
      .token('tok-123')
      .deviceId(cfg.deviceId)
      .build();
    const diffDev = WuKongConfig.builder()
      .serverUrl('wss://im.example.com/ws')
      .uid('alice')
      .token('tok-123')
      .deviceId('other-device')
      .build();
    expect(cfg.equals(sameDev)).toBe(true);
    expect(cfg.equals(diffDev)).toBe(false);

    expect(() =>
      WuKongConfig.builder().serverUrl('http://bad').uid('a').token('t').build()
    ).toThrow(WuKongConfigurationError);
    expect(() =>
      WuKongConfig.builder().serverUrl('ws://ok').uid('').token('t').build()
    ).toThrow(WuKongConfigurationError);
    expect(() =>
      WuKongConfig.builder().serverUrl('ws://ok').uid('a').token(' ').build()
    ).toThrow(WuKongConfigurationError);
  });

  it('encodes unicode payloads as Base64 UTF-8, preserves explicit redDot=false, and supports AgentRouting', () => {
    const params = protocol.buildSendParams(
      'mission-42',
      WuKongChannelType.AGENT_GROUP,
      MessagePayload.text('你好 🦀🙂', { message_id: 'business-owned' }),
      new SendOptions({
        clientMsgNo: 'cmn-1',
        header: new Header({ redDot: false }),
        setting: new MessageSetting({ stream: true }),
        topic: 'ops',
        agentRouting: new AgentRouting({
          wakeUids: ['agent:ops'],
          wakeAll: false,
          traceId: 'tr-1',
          causationMsgId: '987654321',
          hopDepth: 1
        })
      })
    );

    expect(params['clientMsgNo']).toBe('cmn-1');
    expect(params['channelId']).toBe('mission-42');
    expect(params['channelType']).toBe(12);
    expect((params['header'] as Record<string, Object>)['redDot']).toBe(false);
    expect((params['setting'] as Record<string, Object>)['stream']).toBe(true);

    const decoded = JSON.parse(codec.utf8Decode(codec.base64Decode(params['payload'] as string))) as Record<string, Object>;
    expect(decoded['content']).toBe('你好 🦀🙂');
    expect(decoded['message_id']).toBe('business-owned');
    expect((params['agentRouting'] as Record<string, Object>)['traceId']).toBe('tr-1');
  });

  it('rejects transient stream base messages (noPersist or syncOnce with stream=true)', () => {
    expect(() =>
      protocol.buildSendParams(
        'room-1',
        WuKongChannelType.GROUP,
        MessagePayload.text(''),
        new SendOptions({
          header: new Header({ noPersist: true }),
          setting: new MessageSetting({ stream: true })
        })
      )
    ).toThrow(WuKongConfigurationError);

    expect(() =>
      protocol.buildSendParams(
        'room-1',
        WuKongChannelType.GROUP,
        MessagePayload.text(''),
        new SendOptions({
          header: new Header({ syncOnce: true }),
          setting: new MessageSetting({ stream: true })
        })
      )
    ).toThrow(WuKongConfigurationError);

    expect(() =>
      protocol.buildSendParams('', WuKongChannelType.PERSON, MessagePayload.text('hi'))
    ).toThrow(WuKongInvalidChannelError);
  });

  it('normalizes both camelCase and snake_case protocol metadata with camelCase precedence and preserves 63-bit IDs', () => {
    const sendRes = protocol.decodeSendResult({
      messageId: '18446744073709551615',
      message_id: 'wrong',
      messageSeq: 42,
      message_seq: 1,
      reasonCode: 1,
      reason_code: 2
    });
    expect(sendRes.messageId).toBe('18446744073709551615');
    expect(sendRes.messageSeq).toBe(42);
    expect(sendRes.reasonCode).toBe(WuKongReasonCode.SUCCESS);

    const connRes = protocol.decodeConnectResult({
      reason_code: 1,
      node_id: 9,
      server_version: 6
    });
    expect(connRes.reasonCode).toBe(1);
    expect(connRes.nodeId).toBe(9);
    expect(connRes.serverVersion).toBe(6);

    const recvSnake = protocol.decodeRecvMessage({
      header: { no_persist: false, red_dot: true },
      message_id: '7777777777777777777',
      message_seq: 12,
      timestamp: 1735600000,
      channel_id: 'room-1',
      channel_type: 2,
      from_uid: 'bob',
      client_msg_no: 'reply-key',
      payload: { type: 1, content: 'hello', nested_key: 'keep-me' },
      setting: { stream: true }
    });
    expect(recvSnake.messageId).toBe('7777777777777777777');
    expect(recvSnake.clientMsgNo).toBe('reply-key');
    expect(recvSnake.setting?.stream).toBe(true);
    expect(recvSnake.payloadAsRecord()?.['nested_key']).toBe('keep-me');
  });

  it('validates JSON-RPC envelopes strictly', () => {
    expect(() => protocol.parseEnvelope('[]')).toThrow(WuKongProtocolError);
    expect(() => protocol.parseEnvelope('{"jsonrpc":"1.0","id":"1","result":null}')).toThrow(WuKongProtocolError);
    expect(() => protocol.parseEnvelope('{"jsonrpc":"2.0","id":"1"}')).toThrow(WuKongProtocolError);
    expect(() =>
      protocol.parseEnvelope('{"jsonrpc":"2.0","id":"1","result":null,"error":{"code":1,"message":"bad"}}')
    ).toThrow(WuKongProtocolError);

    const pong = protocol.parseEnvelope('{"jsonrpc":"2.0","id":"ping-1","result":null}');
    expect(pong.kind).toBe('response');
    expect(pong.hasResult).toBe(true);
    expect(pong.result).toBeNull();
  });
});
