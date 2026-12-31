import {
  ConnectResult,
  DisconnectInfo,
  EventListenerToken,
  Message,
  MessagePayload,
  WuKongChannelType,
  WuKongConfig,
  WuKongEasySDK,
  WuKongError
} from '@wukongim/easysdk';
import { DevHttpClient } from '../demo/DevHttpClient';

const MAX_DISPLAY_ITEMS: number = 100;
const LOOPBACK_TIMEOUT_MS: number = 10000;

interface DisplayMessage {
  id: string;
  direction: string;
  fromUid: string;
  seq: number;
  text: string;
}

function withTimeout(promise: Promise<void>, timeoutMs: number, label: string): Promise<void> {
  return new Promise<void>((resolve: () => void, reject: (err: Error) => void) => {
    const timer = setTimeout(() => {
      reject(new Error(`${label} timed out`));
    }, timeoutMs);
    promise.then(() => {
      clearTimeout(timer);
      resolve();
    }).catch((err: Object) => {
      clearTimeout(timer);
      reject(err instanceof Error ? err : new Error(label));
    });
  });
}

@Entry
@Component
struct BasicChatPage {
  @State wsUrl: string = 'ws://127.0.0.1:5200';
  @State apiUrl: string = 'http://127.0.0.1:5001';
  @State uid: string = 'alice';
  @State token: string = 'alice-token';
  @State targetChannelId: string = 'bob';
  @State channelType: WuKongChannelType = WuKongChannelType.PERSON;
  @State inputText: string = '你好，来自 HarmonyOS EasySDK';
  @State statusText: string = '未连接';
  @State connected: boolean = false;
  @State messages: Array<DisplayMessage> = [];
  @State logs: Array<string> = [];

  private sdk: WuKongEasySDK | null = null;
  private tokens: Array<EventListenerToken> = [];
  private seenMessageIds: Set<string> = new Set<string>();

  aboutToDisappear(): void {
    this.releaseSdk();
  }

  private appendLog(entry: string): void {
    const next = this.logs.slice();
    next.push(entry);
    if (next.length > MAX_DISPLAY_ITEMS) {
      next.shift();
    }
    this.logs = next;
  }

  private appendMessage(item: DisplayMessage): void {
    if (this.seenMessageIds.has(item.id)) {
      return;
    }
    this.seenMessageIds.add(item.id);
    const next = this.messages.slice();
    next.push(item);
    if (next.length > MAX_DISPLAY_ITEMS) {
      const removed = next.shift();
      if (removed !== undefined) {
        this.seenMessageIds.delete(removed.id);
      }
    }
    this.messages = next;
  }

  private releaseSdk(): void {
    if (this.sdk !== null) {
      for (let i = 0; i < this.tokens.length; i++) {
        this.sdk.removeListener(this.tokens[i]);
      }
      this.tokens = [];
      this.sdk.destroy();
      this.sdk = null;
    }
    this.connected = false;
  }

  private async connectSingle(): Promise<void> {
    this.releaseSdk();
    this.statusText = '连接中...';
    this.appendLog('Initiating single-peer connection');

    try {
      const config = WuKongConfig.builder()
        .serverUrl(this.wsUrl)
        .uid(this.uid)
        .token(this.token)
        .connectionTimeout(15000)
        .requestTimeout(15000)
        .maxReconnectAttempts(5)
        .debugLogging(false)
        .build();

      const peer = WuKongEasySDK.createInstance();
      peer.init(config);

      this.tokens.push(peer.onConnect((res: ConnectResult) => {
        this.connected = true;
        this.statusText = `已连接 (node=${res.nodeId})`;
        this.appendLog(`Connected (node=${res.nodeId})`);
      }));
      this.tokens.push(peer.onDisconnect((info: DisconnectInfo) => {
        this.connected = false;
        this.statusText = `已断开 (code=${info.code})`;
        this.appendLog(`Disconnected (code=${info.code}, manual=${info.isManual})`);
      }));
      this.tokens.push(peer.onMessage((msg: Message) => {
        const rec = msg.payloadAsRecord();
        const content = rec !== null && typeof rec['content'] === 'string'
          ? (rec['content'] as string)
          : msg.payloadAsString();
        this.appendMessage({
          id: msg.messageId,
          direction: 'RECV',
          fromUid: msg.fromUid,
          seq: msg.messageSeq,
          text: content
        });
        this.appendLog(`Message received (seq=${msg.messageSeq}, channelType=${msg.channelType})`);
      }));
      this.tokens.push(peer.onError((err: WuKongError) => {
        this.appendLog(`SDK error (code=${err.code})`);
      }));

      this.sdk = peer;
      await peer.connect();
    } catch (_err) {
      this.releaseSdk();
      this.statusText = '连接失败';
      this.appendLog('Connection attempt failed');
    }
  }

  private async sendMessage(): Promise<void> {
    if (this.sdk === null || !this.connected) {
      this.appendLog('Cannot send: not connected');
      return;
    }
    const text = this.inputText.trim();
    const channelId = this.targetChannelId.trim();
    if (text.length === 0 || channelId.length === 0) {
      return;
    }
    try {
      const ack = await this.sdk.send(
        channelId,
        this.channelType,
        MessagePayload.text(text)
      );
      this.appendMessage({
        id: ack.messageId,
        direction: this.channelType === WuKongChannelType.GROUP ? 'GROUP SENT' : 'SENT',
        fromUid: this.uid,
        seq: ack.messageSeq,
        text: text
      });
      this.appendLog(`SEND completed (seq=${ack.messageSeq}, channelType=${this.channelType})`);
    } catch (_err) {
      this.appendLog('SEND failed');
    }
  }

  /**
   * One-tap in-process two-peer verification (Alice <-> Bob) with bounded timeouts.
   */
  private async runAliceBobLoopback(): Promise<void> {
    this.appendLog('Starting Alice <-> Bob loopback verification');
    const alice = WuKongEasySDK.createInstance();
    const bob = WuKongEasySDK.createInstance();
    try {
      const devHttp = new DevHttpClient(this.apiUrl);
      await devHttp.registerToken('alice', 'alice-demo-token', 0);
      await devHttp.registerToken('bob', 'bob-demo-token', 0);

      alice.init(WuKongConfig.builder()
        .serverUrl(this.wsUrl)
        .uid('alice')
        .token('alice-demo-token')
        .connectionTimeout(10000)
        .maxReconnectAttempts(0)
        .debugLogging(false)
        .build());

      bob.init(WuKongConfig.builder()
        .serverUrl(this.wsUrl)
        .uid('bob')
        .token('bob-demo-token')
        .connectionTimeout(10000)
        .maxReconnectAttempts(0)
        .debugLogging(false)
        .build());

      let bobReceived = false;
      let aliceReceived = false;
      const bobPromise = new Promise<void>((resolve: () => void) => {
        bob.onMessage((msg: Message) => {
          const rec = msg.payloadAsRecord();
          const text = rec !== null && typeof rec['content'] === 'string' ? (rec['content'] as string) : '';
          this.appendMessage({
            id: `bob-${msg.messageId}`,
            direction: 'BOB RECV',
            fromUid: msg.fromUid,
            seq: msg.messageSeq,
            text: text
          });
          bobReceived = true;
          resolve();
        });
      });

      const alicePromise = new Promise<void>((resolve: () => void) => {
        alice.onMessage((msg: Message) => {
          const rec = msg.payloadAsRecord();
          const text = rec !== null && typeof rec['content'] === 'string' ? (rec['content'] as string) : '';
          this.appendMessage({
            id: `alice-${msg.messageId}`,
            direction: 'ALICE RECV',
            fromUid: msg.fromUid,
            seq: msg.messageSeq,
            text: text
          });
          aliceReceived = true;
          resolve();
        });
      });

      await alice.connect();
      await bob.connect();
      this.appendLog('Alice & Bob connected');

      const ack1 = await alice.send('bob', WuKongChannelType.PERSON, MessagePayload.text('你好 Bob (HarmonyOS)'));
      this.appendLog(`Alice -> Bob SEND ok (seq=${ack1.messageSeq})`);
      await withTimeout(bobPromise, LOOPBACK_TIMEOUT_MS, 'Bob receive');

      const ack2 = await bob.send('alice', WuKongChannelType.PERSON, MessagePayload.text('收到 Alice!'));
      this.appendLog(`Bob -> Alice SEND ok (seq=${ack2.messageSeq})`);
      await withTimeout(alicePromise, LOOPBACK_TIMEOUT_MS, 'Alice receive');

      if (bobReceived && aliceReceived) {
        this.statusText = 'Alice ↔ Bob 双向验证通过';
        this.appendLog('Loopback verification PASSED');
      }
    } catch (_err) {
      this.statusText = '双端验证失败';
      this.appendLog('Loopback verification FAILED');
    } finally {
      alice.destroy();
      bob.destroy();
    }
  }

  build() {
    Column({ space: 8 }) {
      Column({ space: 4 }) {
        Row() {
          Button('返回')
            .height(32)
            .fontSize(13)
            .onClick(() => {
              this.getUIContext().getRouter().back();
            })
          Text('基础收发 Demo')
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .margin({ left: 12 })
          Blank()
        }
        .width('100%')

        Text(this.statusText)
          .fontSize(12)
          .fontColor(this.connected ? '#059669' : '#6B7280')
          .width('100%')
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: 12 })

      Column({ space: 8 }) {
        TextInput({ placeholder: 'WebSocket 地址 (ws://host:5200)', text: this.wsUrl })
          .height(38)
          .onChange((val: string) => { this.wsUrl = val; })
        TextInput({ placeholder: '开发 HTTP API 地址 (仅双端自测用)', text: this.apiUrl })
          .height(38)
          .onChange((val: string) => { this.apiUrl = val; })
        Row({ space: 8 }) {
          TextInput({ placeholder: '当前 UID', text: this.uid })
            .layoutWeight(1)
            .height(38)
            .onChange((val: string) => { this.uid = val; })
          TextInput({ placeholder: '目标 Channel ID', text: this.targetChannelId })
            .layoutWeight(1)
            .height(38)
            .onChange((val: string) => { this.targetChannelId = val; })
        }
        Row({ space: 8 }) {
          Button('单聊 (PERSON)')
            .layoutWeight(1)
            .height(34)
            .fontSize(12)
            .backgroundColor(this.channelType === WuKongChannelType.PERSON ? '#2563EB' : '#9CA3AF')
            .onClick(() => { this.channelType = WuKongChannelType.PERSON; })
          Button('群聊 (GROUP)')
            .layoutWeight(1)
            .height(34)
            .fontSize(12)
            .backgroundColor(this.channelType === WuKongChannelType.GROUP ? '#2563EB' : '#9CA3AF')
            .onClick(() => { this.channelType = WuKongChannelType.GROUP; })
        }
        TextInput({ placeholder: 'Token', text: this.token })
          .height(38)
          .type(InputType.Password)
          .onChange((val: string) => { this.token = val; })

        Row({ space: 8 }) {
          Button(this.connected ? '断开' : '连接')
            .layoutWeight(1)
            .height(38)
            .onClick(() => {
              if (this.connected) {
                this.releaseSdk();
                this.statusText = '已断开';
              } else {
                this.connectSingle();
              }
            })
          Button('一键双端互发测试')
            .layoutWeight(1)
            .height(38)
            .backgroundColor('#0F766E')
            .onClick(() => {
              this.runAliceBobLoopback();
            })
        }
      }
      .width('100%')
      .padding({ left: 12, right: 12 })

      Row({ space: 8 }) {
        TextInput({ placeholder: '输入消息内容', text: this.inputText })
          .layoutWeight(1)
          .height(40)
          .onChange((val: string) => { this.inputText = val; })
        Button('发送')
          .height(40)
          .enabled(this.connected)
          .onClick(() => { this.sendMessage(); })
      }
      .width('100%')
      .padding({ left: 12, right: 12 })

      Text('消息记录（最多显示 100 条）')
        .fontSize(13)
        .fontWeight(FontWeight.Medium)
        .width('100%')
        .padding({ left: 12 })

      List({ space: 6 }) {
        ForEach(this.messages, (item: DisplayMessage) => {
          ListItem() {
            Column({ space: 2 }) {
              Text(`[${item.direction}] from=${item.fromUid} seq=${item.seq}`)
                .fontSize(11)
                .fontColor('#6B7280')
              Text(item.text)
                .fontSize(14)
                .fontColor('#111827')
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
            .padding(8)
            .backgroundColor(item.direction.includes('SENT') ? '#EFF6FF' : '#F3F4F6')
            .borderRadius(8)
          }
        }, (item: DisplayMessage) => item.id)
      }
      .layoutWeight(1)
      .width('100%')
      .padding({ left: 12, right: 12 })

      List({ space: 2 }) {
        ForEach(this.logs, (line: string, index: number) => {
          ListItem() {
            Text(line)
              .fontSize(11)
              .fontColor('#4B5563')
          }
        }, (line: string, index: number) => `${index}-${line}`)
      }
      .height(92)
      .width('100%')
      .padding({ left: 12, right: 12, bottom: 12 })
      .backgroundColor('#F9FAFB')
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#FFFFFF')
  }
}
