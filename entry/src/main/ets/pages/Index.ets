@Entry
@Component
struct Index {
  build() {
    Column({ space: 16 }) {
      Text('WuKongEasySDK HarmonyOS')
        .fontSize(24)
        .fontWeight(FontWeight.Bold)
        .fontColor('#111827')
        .margin({ top: 32 })

      Text('@wukongim/easysdk · HarmonyOS NEXT (API 12+)')
        .fontSize(14)
        .fontColor('#6B7280')

      Column({ space: 12 }) {
        Button('基础在线收发 Demo（单聊 / 群聊 / 双端互发）')
          .width('100%')
          .height(48)
          .backgroundColor('#2563EB')
          .fontColor('#FFFFFF')
          .borderRadius(10)
          .onClick(() => {
            this.getUIContext().getRouter().pushUrl({ url: 'pages/BasicChatPage' });
          })

        Button('AI 流式聊天 Demo（SendOptions + CustomEvent + 快照恢复）')
          .width('100%')
          .height(48)
          .backgroundColor('#0F766E')
          .fontColor('#FFFFFF')
          .borderRadius(10)
          .onClick(() => {
            this.getUIContext().getRouter().pushUrl({ url: 'pages/StreamingChatPage' });
          })
      }
      .width('100%')
      .padding({ left: 20, right: 20, top: 20 })

      Column({ space: 8 }) {
        Text('开发联调提示')
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor('#374151')
        Text('模拟器或真机连接宿主机 WuKongIM 时，请填写开发机局域网 IP（如 ws://192.168.x.x:5200），不要使用 localhost。生产环境请使用 WSS，并由受信业务后端签发短期 Token。')
          .fontSize(12)
          .fontColor('#6B7280')
          .lineHeight(18)
      }
      .width('90%')
      .padding(14)
      .backgroundColor('#F3F4F6')
      .borderRadius(10)
      .margin({ top: 16 })
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#FFFFFF')
  }
}
