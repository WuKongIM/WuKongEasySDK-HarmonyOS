import {
  EventListenerToken,
  EventNotification,
  Message,
  MessagePayload,
  MessageSetting,
  SendOptions,
  WuKongChannelType,
  WuKongConfig,
  WuKongEasySDK
} from '@wukongim/easysdk';
import { buildTextSnapshotPayload, DemoHarmonyCodec, DevHttpClient, StreamEventTarget } from '../demo/DevHttpClient';
import { StreamRow, StreamTimeline } from '../stream/StreamTimeline';

const MAX_BUFFERED_EVENTS: number = 2048;

enum StreamDemoMode {
  COMPLETE = 'complete',
  CANCEL = 'cancel',
  ERROR = 'error'
}

interface DisplayStreamRow {
  key: string;
  user: boolean;
  text: string;
  status: string;
  sequence: number;
}

@Entry
@Component
struct StreamingChatPage {
  @State wsUrl: string = 'ws://127.0.0.1:5200';
  @State apiUrl: string = 'http://127.0.0.1:5001';
  @State roomId: string = 'harmony-stream-room';
  @State promptText: string = '请用一句话介绍鸿蒙 EasySDK';
  @State statusText: string = '未初始化';
  @State ready: boolean = false;
  @State rows: Array<DisplayStreamRow> = [];

  private readonly codec: DemoHarmonyCodec = new DemoHarmonyCodec();
  private timeline: StreamTimeline | null = null;
  private reader: WuKongEasySDK | null = null;
  private producer: WuKongEasySDK | null = null;
  private tokens: Array<EventListenerToken> = [];
  private recovering: boolean = false;
  private recoveryGeneration: number = 0;
  private bufferedMessages: Array<Message> = [];
  private bufferedEvents: Array<EventNotification> = [];

  aboutToDisappear(): void {
    this.releasePeers();
  }

  private releasePeers(): void {
    this.recoveryGeneration++;
    this.recovering = false;
    this.bufferedMessages = [];
    this.bufferedEvents = [];
    if (this.reader !== null) {
      for (let i = 0; i < this.tokens.length; i++) {
        this.reader.removeListener(this.tokens[i]);
      }
      this.tokens = [];
      this.reader.destroy();
      this.reader = null;
    }
    if (this.producer !== null) {
      this.producer.destroy();
      this.producer = null;
    }
    this.ready = false;
  }

  private refreshRows(): void {
    if (this.timeline === null) {
      this.rows = [];
      return;
    }
    const source: Array<StreamRow> = this.timeline.getRows();
    const mapped: Array<DisplayStreamRow> = [];
    for (let i = 0; i < source.length; i++) {
      const r = source[i];
      mapped.push({
        key: r.key,
        user: r.user,
        text: r.text,
        status: r.status,
        sequence: r.sequence
      });
    }
    this.rows = mapped;
  }

  private async setupAndConnect(): Promise<void> {
    this.releasePeers();
    this.statusText = '正在创建开发演示会话...';
    this.timeline = new StreamTimeline(this.roomId, this.codec, WuKongChannelType.GROUP);

    try {
      const devHttp = new DevHttpClient(this.apiUrl);
      await devHttp.registerToken('harmony-reader', 'reader-demo-token', 0);
      await devHttp.registerToken('harmony-agent', 'agent-demo-token', 0);
      await devHttp.createGroup(this.roomId, ['harmony-reader', 'harmony-agent']);

      const readerSdk = WuKongEasySDK.createInstance();
      readerSdk.init(WuKongConfig.builder()
        .serverUrl(this.wsUrl)
        .uid('harmony-reader')
        .token('reader-demo-token')
        .connectionTimeout(15000)
        .maxReconnectAttempts(5)
        .debugLogging(false)
        .build());

      const producerSdk = WuKongEasySDK.createInstance();
      producerSdk.init(WuKongConfig.builder()
        .serverUrl(this.wsUrl)
        .uid('harmony-agent')
        .token('agent-demo-token')
        .connectionTimeout(15000)
        .maxReconnectAttempts(5)
        .debugLogging(false)
        .build());

      this.tokens.push(readerSdk.onConnect(() => {
        this.recoverHistory();
      }));
      this.tokens.push(readerSdk.onMessage((msg: Message) => {
        if (this.recovering) {
          if (this.bufferedMessages.length < MAX_BUFFERED_EVENTS) {
            this.bufferedMessages.push(msg);
          }
          return;
        }
        if (this.timeline !== null) {
          this.timeline.receive(msg);
          this.refreshRows();
        }
      }));
      this.tokens.push(readerSdk.onCustomEvent((event: EventNotification) => {
        if (this.recovering) {
          if (this.bufferedEvents.length < MAX_BUFFERED_EVENTS) {
            this.bufferedEvents.push(event);
          }
          return;
        }
        if (this.timeline !== null) {
          this.timeline.applyEvent(event);
          this.refreshRows();
        }
      }));

      this.reader = readerSdk;
      this.producer = producerSdk;

      await readerSdk.connect();
      await producerSdk.connect();
      this.ready = true;
      this.statusText = '已就绪（Reader + Producer 双实例）';
    } catch (_err) {
      this.releasePeers();
      this.statusText = '初始化或连接失败';
    }
  }

  private async reconnectReader(): Promise<void> {
    if (this.reader === null) {
      return;
    }
    this.statusText = '正在重连读端并恢复快照...';
    try {
      this.reader.disconnect();
      await this.reader.connect();
    } catch (_err) {
      this.statusText = '重连读端失败';
    }
  }

  private async recoverHistory(): Promise<void> {
    if (this.timeline === null) {
      return;
    }
    const generation = ++this.recoveryGeneration;
    this.recovering = true;
    this.bufferedMessages = [];
    this.bufferedEvents = [];
    try {
      const devHttp = new DevHttpClient(this.apiUrl);
      const history = await devHttp.syncChannelMessages('harmony-reader', this.roomId, WuKongChannelType.GROUP);
      if (generation !== this.recoveryGeneration || this.timeline === null) {
        return;
      }
      this.timeline.restore(history);
      for (let i = 0; i < this.bufferedMessages.length; i++) {
        this.timeline.receive(this.bufferedMessages[i]);
      }
      for (let i = 0; i < this.bufferedEvents.length; i++) {
        this.timeline.applyEvent(this.bufferedEvents[i]);
      }
      this.bufferedMessages = [];
      this.bufferedEvents = [];
      this.refreshRows();
      this.statusText = '快照恢复完成';
    } catch (_err) {
      if (generation === this.recoveryGeneration) {
        this.statusText = '历史快照恢复失败';
      }
    } finally {
      if (generation === this.recoveryGeneration) {
        this.recovering = false;
      }
    }
  }

  private async runSimulatedStream(mode: StreamDemoMode): Promise<void> {
    if (!this.ready || this.reader === null || this.producer === null) {
      return;
    }
    const devHttp = new DevHttpClient(this.apiUrl);
    const questionKey = `q-${this.codec.randomUUID().substring(0, 8)}`;
    const replyKey = `reply-${this.codec.randomUUID().substring(0, 8)}`;
    const target: StreamEventTarget = {
      channelId: this.roomId,
      channelType: WuKongChannelType.GROUP,
      fromUid: 'harmony-agent',
      clientMsgNo: replyKey
    };
    try {
      await this.reader.send(
        this.roomId,
        WuKongChannelType.GROUP,
        MessagePayload.text(this.promptText),
        new SendOptions({ clientMsgNo: questionKey })
      );

      await this.producer.send(
        this.roomId,
        WuKongChannelType.GROUP,
        MessagePayload.text(''),
        new SendOptions({
          clientMsgNo: replyKey,
          setting: new MessageSetting({ stream: true })
        })
      );

      const openPayload: Record<string, Object> = {};
      openPayload['kind'] = 'text';
      await devHttp.appendStreamEvent(target, `${replyKey}:1`, 'stream.open', openPayload, 'main');

      const chunks: Array<string> = ['你好🙂，', '这是来自 ', 'HarmonyOS ', 'EasySDK 的流式回复。'];
      let accumulated = '';
      for (let i = 0; i < chunks.length; i++) {
        const deltaPayload: Record<string, Object> = {};
        deltaPayload['kind'] = 'text';
        deltaPayload['delta'] = chunks[i];
        await devHttp.appendStreamEvent(target, `${replyKey}:${i + 2}`, 'stream.delta', deltaPayload, 'main');
        accumulated += chunks[i];
        if (mode === StreamDemoMode.CANCEL && i === 1) {
          await devHttp.appendStreamEvent(
            target, `${replyKey}:cancel`, 'stream.cancel', buildTextSnapshotPayload(accumulated), 'main'
          );
          break;
        }
        if (mode === StreamDemoMode.ERROR && i === 1) {
          await devHttp.appendStreamEvent(
            target, `${replyKey}:error`, 'stream.error', buildTextSnapshotPayload(accumulated), 'main'
          );
          break;
        }
      }

      await devHttp.appendStreamEvent(target, `${replyKey}:finish`, 'stream.finish', buildTextSnapshotPayload(accumulated));
      this.statusText = `流式演示完成 (${mode})`;
    } catch (_err) {
      this.statusText = '流式演示执行失败';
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
          Text('AI 流式聊天 Demo')
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .margin({ left: 12 })
          Blank()
        }
        .width('100%')

        Text(this.statusText)
          .fontSize(12)
          .fontColor('#0F766E')
          .width('100%')
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: 12 })

      Column({ space: 8 }) {
        TextInput({ placeholder: 'WebSocket 地址', text: this.wsUrl })
          .height(38)
          .onChange((val: string) => { this.wsUrl = val; })
        TextInput({ placeholder: 'HTTP API 地址 (开发演示用)', text: this.apiUrl })
          .height(38)
          .onChange((val: string) => { this.apiUrl = val; })
        Row({ space: 8 }) {
          Button('创建会话并连接')
            .layoutWeight(1)
            .height(38)
            .backgroundColor('#0F766E')
            .onClick(() => { this.setupAndConnect(); })
          Button('重连并恢复快照')
            .layoutWeight(1)
            .height(38)
            .enabled(this.ready)
            .onClick(() => { this.reconnectReader(); })
        }
        Row({ space: 8 }) {
          Button('完整流')
            .layoutWeight(1)
            .height(34)
            .enabled(this.ready)
            .onClick(() => { this.runSimulatedStream(StreamDemoMode.COMPLETE); })
          Button('模拟取消')
            .layoutWeight(1)
            .height(34)
            .enabled(this.ready)
            .onClick(() => { this.runSimulatedStream(StreamDemoMode.CANCEL); })
          Button('模拟失败')
            .layoutWeight(1)
            .height(34)
            .enabled(this.ready)
            .onClick(() => { this.runSimulatedStream(StreamDemoMode.ERROR); })
        }
      }
      .width('100%')
      .padding({ left: 12, right: 12 })

      List({ space: 8 }) {
        ForEach(this.rows, (row: DisplayStreamRow) => {
          ListItem() {
            Column({ space: 4 }) {
              Row() {
                Text(row.user ? '用户' : 'AI 助手')
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(row.user ? '#1D4ED8' : '#0F766E')
                Blank()
                Text(row.status)
                  .fontSize(11)
                  .fontColor('#6B7280')
              }
              .width('100%')
              Text(row.text.length > 0 ? row.text : '...')
                .fontSize(14)
                .fontColor('#111827')
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
            .padding(10)
            .backgroundColor(row.user ? '#EFF6FF' : '#F0FDFA')
            .borderRadius(10)
          }
        }, (row: DisplayStreamRow) => `${row.key}-${row.status}-${row.text.length}`)
      }
      .layoutWeight(1)
      .width('100%')
      .padding({ left: 12, right: 12, bottom: 12 })
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#FFFFFF')
  }
}
