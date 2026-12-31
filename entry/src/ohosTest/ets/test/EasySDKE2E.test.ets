import { abilityDelegatorRegistry } from '@kit.TestKit';
import { describe, expect, it } from '@ohos/hypium';
import {
  EventNotification,
  Message,
  MessagePayload,
  MessageSetting,
  SendOptions,
  SendResult,
  WuKongAuthenticationError,
  WuKongChannelType,
  WuKongConfig,
  WuKongEasySDK,
  WuKongReasonCode
} from '@wukongim/easysdk';
import { buildTextSnapshotPayload, DemoHarmonyCodec, DevHttpClient, StreamEventTarget } from '../../../main/ets/demo/DevHttpClient';
import { StreamTimeline } from '../../../main/ets/stream/StreamTimeline';

function readParam(name: string, fallback: string): string {
  const args = abilityDelegatorRegistry.getArguments();
  const params = args.parameters;
  if (params !== undefined && params[name] !== undefined && params[name].length > 0) {
    return params[name];
  }
  return fallback;
}

function sleep(ms: number): Promise<void> {
  return new Promise<void>((resolve: () => void) => {
    setTimeout(() => {
      resolve();
    }, ms);
  });
}

export default function easySdkE2ETest() {
  describe('WuKongEasySDKE2ETest', () => {
    it('bidirectional_person_group_heartbeat_and_streaming_against_live_wukongim', 0, async (done: Function) => {
      const wsUrl = readParam('wsUrl', 'ws://127.0.0.1:15200');
      const apiUrl = readParam('apiUrl', 'http://127.0.0.1:15001');
      const codec = new DemoHarmonyCodec();
      const httpClient = new DevHttpClient(apiUrl);
      const suffix = codec.randomUUID().substring(0, 8);
      const aliceUid = `hm_alice_${suffix}`;
      const bobUid = `hm_bob_${suffix}`;
      const groupId = `hm_group_${suffix}`;

      const alice = WuKongEasySDK.createInstance();
      const bob = WuKongEasySDK.createInstance();
      const badPeer = WuKongEasySDK.createInstance();

      try {
        await httpClient.registerToken(aliceUid, 'alice-tok', 0);
        await httpClient.registerToken(bobUid, 'bob-tok', 0);
        await httpClient.createGroup(groupId, [aliceUid, bobUid]);

        // 1. Verify bad token fails authentication cleanly.
        badPeer.init(WuKongConfig.builder()
          .serverUrl(wsUrl)
          .uid(aliceUid)
          .token('wrong-token')
          .connectionTimeout(5000)
          .maxReconnectAttempts(0)
          .debugLogging(false)
          .build());
        let authFailed = false;
        try {
          await badPeer.connect();
        } catch (err) {
          authFailed = err instanceof WuKongAuthenticationError;
        }
        expect(authFailed).assertTrue();
        badPeer.destroy();

        // 2. Connect Alice & Bob independently with 1s heartbeat interval.
        alice.init(WuKongConfig.builder()
          .serverUrl(wsUrl)
          .uid(aliceUid)
          .token('alice-tok')
          .connectionTimeout(10000)
          .pingInterval(1000)
          .pongTimeout(3000)
          .maxReconnectAttempts(0)
          .debugLogging(false)
          .build());
        bob.init(WuKongConfig.builder()
          .serverUrl(wsUrl)
          .uid(bobUid)
          .token('bob-tok')
          .connectionTimeout(10000)
          .pingInterval(1000)
          .pongTimeout(3000)
          .maxReconnectAttempts(0)
          .debugLogging(false)
          .build());

        const timeline = new StreamTimeline(groupId, codec, WuKongChannelType.GROUP);
        let bobPersonText = '';
        let alicePersonText = '';
        let bobGroupText = '';
        let streamFinished = false;
        let aliceSendAckCount = 0;

        alice.onSendAck((_ack: SendResult) => {
          aliceSendAckCount++;
        });

        const bobRecvPerson = new Promise<void>((resolve: () => void) => {
          bob.onMessage((msg: Message) => {
            if (msg.channelType === WuKongChannelType.PERSON && msg.fromUid === aliceUid) {
              const rec = msg.payloadAsRecord();
              bobPersonText = rec !== null && typeof rec['content'] === 'string' ? (rec['content'] as string) : '';
              resolve();
            }
          });
        });

        const bobRecvGroup = new Promise<void>((resolve: () => void) => {
          bob.onMessage((msg: Message) => {
            if (msg.channelType === WuKongChannelType.GROUP && msg.channelId === groupId) {
              timeline.receive(msg);
              const isStream = msg.setting !== undefined && msg.setting.stream;
              if (!isStream && msg.fromUid === aliceUid) {
                const rec = msg.payloadAsRecord();
                bobGroupText = rec !== null && typeof rec['content'] === 'string' ? (rec['content'] as string) : '';
                resolve();
              }
            }
          });
        });

        const aliceRecvPerson = new Promise<void>((resolve: () => void) => {
          alice.onMessage((msg: Message) => {
            if (msg.channelType === WuKongChannelType.PERSON && msg.fromUid === bobUid) {
              const rec = msg.payloadAsRecord();
              alicePersonText = rec !== null && typeof rec['content'] === 'string' ? (rec['content'] as string) : '';
              resolve();
            }
          });
        });

        const streamDone = new Promise<void>((resolve: () => void) => {
          bob.onCustomEvent((evt: EventNotification) => {
            timeline.applyEvent(evt);
            if (evt.type === 'stream.finish') {
              streamFinished = true;
              resolve();
            }
          });
        });

        await alice.connect();
        await bob.connect();
        expect(alice.isConnected()).assertTrue();
        expect(bob.isConnected()).assertTrue();

        // 3. Bidirectional person chat + onSendAck verification.
        const ack1 = await alice.send(bobUid, WuKongChannelType.PERSON, MessagePayload.text('Hello Bob 你好🙂'));
        expect(ack1.reasonCode).assertEqual(WuKongReasonCode.SUCCESS);
        expect(aliceSendAckCount >= 1).assertTrue();
        await bobRecvPerson;
        expect(bobPersonText).assertEqual('Hello Bob 你好🙂');

        const ack2 = await bob.send(aliceUid, WuKongChannelType.PERSON, MessagePayload.text('Reply from Bob'));
        expect(ack2.reasonCode).assertEqual(WuKongReasonCode.SUCCESS);
        await aliceRecvPerson;
        expect(alicePersonText).assertEqual('Reply from Bob');

        // 4. Ordinary group chat message.
        const groupAck = await alice.send(groupId, WuKongChannelType.GROUP, MessagePayload.text('Group hello 群消息'));
        expect(groupAck.reasonCode).assertEqual(WuKongReasonCode.SUCCESS);
        await bobRecvGroup;
        expect(bobGroupText).assertEqual('Group hello 群消息');

        // 5. Durable streaming base message + live CustomEvent delivery + /channel/messagesync recovery.
        const replyKey = `reply_${suffix}`;
        const streamAck = await alice.send(
          groupId,
          WuKongChannelType.GROUP,
          MessagePayload.text(''),
          new SendOptions({
            clientMsgNo: replyKey,
            setting: new MessageSetting({ stream: true })
          })
        );
        expect(streamAck.reasonCode).assertEqual(WuKongReasonCode.SUCCESS);

        const streamTarget: StreamEventTarget = {
          channelId: groupId,
          channelType: WuKongChannelType.GROUP,
          fromUid: aliceUid,
          clientMsgNo: replyKey
        };

        const openPayload: Record<string, Object> = {};
        openPayload['kind'] = 'text';
        await httpClient.appendStreamEvent(streamTarget, `${replyKey}:1`, 'stream.open', openPayload, 'main');

        const delta1: Record<string, Object> = {};
        delta1['kind'] = 'text';
        delta1['delta'] = '你好🙂';
        await httpClient.appendStreamEvent(streamTarget, `${replyKey}:2`, 'stream.delta', delta1, 'main');

        const delta2: Record<string, Object> = {};
        delta2['kind'] = 'text';
        delta2['delta'] = '鸿蒙流式!';
        await httpClient.appendStreamEvent(streamTarget, `${replyKey}:3`, 'stream.delta', delta2, 'main');

        await httpClient.appendStreamEvent(
          streamTarget, `${replyKey}:4`, 'stream.finish', buildTextSnapshotPayload('你好🙂鸿蒙流式!')
        );

        await streamDone;
        expect(streamFinished).assertTrue();
        const rows = timeline.getRows();
        expect(rows.length >= 1).assertTrue();
        expect(rows[rows.length - 1].text).assertEqual('你好🙂鸿蒙流式!');
        expect(rows[rows.length - 1].status).assertEqual('完成');

        // 6. Verify real heartbeat keepalive over > 1.3s without disconnect.
        await sleep(1300);
        expect(alice.isConnected()).assertTrue();
        expect(bob.isConnected()).assertTrue();

        // 7. History snapshot recovery via /channel/messagesync.
        const recovered = new StreamTimeline(groupId, codec, WuKongChannelType.GROUP);
        const history = await httpClient.syncChannelMessages(bobUid, groupId, WuKongChannelType.GROUP);
        recovered.restore(history);
        const recoveredRows = recovered.getRows();
        let foundStreamRow = false;
        for (let i = 0; i < recoveredRows.length; i++) {
          if (recoveredRows[i].key === replyKey) {
            expect(recoveredRows[i].text).assertEqual('你好🙂鸿蒙流式!');
            expect(recoveredRows[i].status).assertEqual('完成');
            foundStreamRow = true;
          }
        }
        expect(foundStreamRow).assertTrue();

        done();
      } finally {
        alice.destroy();
        bob.destroy();
        badPeer.destroy();
      }
    });
  });
}
