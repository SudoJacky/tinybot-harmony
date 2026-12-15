import { pasteboard } from '@kit.BasicServicesKit';
import { AppearanceStyle } from '../common/AppearanceStyle';
import { Btn, Font, Space } from '../common/Theme';
import { IconButton } from '../common/Widgets';
import { BUILTIN_SKILL_DOCUMENTS } from '../model/BuiltinSkillCatalog';
import { t } from '../model/I18n';
import { LinuxWebOptions, webOptions, webUrl } from '../services/LinuxWeb';
import { linuxRuntime } from '../services/LinuxRuntime';
import { LinuxScript } from '../viewmodel/LinuxScript';

export function insertWebExample(script: LinuxScript): void {
  if (script.source || script.outputs.trim()) { return; }
  const example = BUILTIN_SKILL_DOCUMENTS.find((item) => item.name === 'linux')?.files.find((file) =>
    file.path === 'references/server.py');
  if (!example) { script.error = t('找不到内置 Web 示例。'); return; }
  script.chooseLanguage('python');
  script.source = example.content;
  script.webExample = true;
  script.showCode();
}

@Component
export struct LinuxWebLink {
  @Prop url: string = '';
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();

  private async copy(): Promise<void> {
    const prompt = this.getUIContext().getPromptAction();
    try {
      await pasteboard.getSystemPasteboard().setData(pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, this.url));
      prompt.showToast({ message: t('已复制') });
    } catch (error) { prompt.showToast({ message: t('复制失败：') + (error as Error).message }); }
  }

  build() {
    Row({ space: Space.sm }) {
      Text(this.url).id('linux-web-url').fontFamily('monospace').fontSize(14).fontColor(this.appearance.accent)
        .layoutWeight(1).copyOption(CopyOptions.LocalDevice)
      IconButton({ icon: $r('sys.symbol.rectangle_on_rectangle'), label: t('复制'), compId: 'linux-web-copy',
        iconSize: 17, onTap: () => this.copy() })
    }.width('100%')
  }
}

@Component
export struct LinuxWebPanel {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @ObjectLink script: LinuxScript;
  @Prop writable: boolean = false;
  @State private guest: string = '8000';
  @State private host: string = '8080';
  @State private checking: boolean = false;
  onStart: (options: LinuxWebOptions) => void = () => {};
  onBack: () => void = () => {};
  onManage: () => void = () => {};
  private visible: boolean = false;

  aboutToAppear(): void { this.visible = true; }
  aboutToDisappear(): void { this.visible = false; }

  private async start(lan: boolean): Promise<void> {
    if (!this.writable || this.checking) { return; }
    this.checking = true;
    this.script.error = '';
    try {
      const job = this.script.job();
      if (job.outputPath || job.outputPaths) { throw new Error(t('Web 应用仅支持独立脚本和输入文件。')); }
      const options = await webOptions(this.host, this.guest, lan);
      if (!this.visible || !this.writable) { return; }
      if (lan) {
        const approved = await new Promise<boolean>((resolve) => {
          this.getUIContext().showAlertDialog({ systemMaterial: this.appearance.surface, title: t('允许局域网访问？'),
            message: webUrl(options) + '\n\n' + t('同一网络的其他设备可访问此服务。连接未加密，Tinybot 不提供登录保护。仅在可信网络上分享。'),
            primaryButton: { value: t('取消'), action: () => resolve(false) }, cancel: () => resolve(false),
            secondaryButton: { value: t('仅本次允许'), action: () => resolve(true) } });
        });
        if (!approved || !this.visible || !this.writable) { return; }
      }
      if (JSON.stringify(this.script.job()) !== JSON.stringify(job)) {
        throw new Error(t('脚本已更改，请重新确认。'));
      }
      this.onStart(options);
    } catch (error) { this.script.error = (error as Error).message; }
    finally { this.checking = false; }
  }

  @Builder
  private port(host: boolean) {
    Column({ space: Space.sm }) {
      Text(host ? t('访问端口') : t('Linux 端口')).fontFamily(this.appearance.fontFamily)
        .fontColor($r('app.color.text_primary')).fontSize(Font.small)
      TextInput({ text: host ? this.host : this.guest }).id(host ? 'linux-web-host-port' : 'linux-web-guest-port')
        .type(InputType.Number).maxLength(5).enabled(!this.checking)
        .onChange((value: string) => { if (host) { this.host = value; } else { this.guest = value; } })
    }.alignItems(HorizontalAlign.Start).layoutWeight(1)
  }

  build() {
    Column({ space: Space.md }) {
      Row() {
        IconButton({ chevron: 'left', label: t('返回代码'), compId: 'linux-web-back', onTap: this.onBack })
        Text(t('Web 应用')).fontSize(Font.title).fontWeight(FontWeight.Medium).fontColor($r('app.color.text_primary'))
        Blank()
        if (!this.script.source && !this.script.outputs.trim() && this.writable) {
          Button(t('插入示例')).id('linux-web-example').attributeModifier(Btn.tonalSmall).onClick(() => insertWebExample(this.script))
        }
      }.width('100%')
      Row({ space: Space.md }) {
        this.port(true)
        this.port(false)
      }.width('100%')
      Text(t('脚本需监听 0.0.0.0:$PORT。运行期间独占任务通道，仅导入所选输入文件。'))
        .fontFamily(this.appearance.fontFamily).fontSize(Font.small).fontColor($r('app.color.text_secondary'))
      if (!linuxRuntime.snapshot().settings.allowNetwork) {
        Button(t('沙盒管理')).id('linux-web-manage').attributeModifier(Btn.tonalSmall).onClick(this.onManage)
      } else {
        Row({ space: Space.sm }) {
          Button(t('仅本机启动')).id('linux-web-local').attributeModifier(Btn.primarySmall).onClick(() => this.start(false))
          Button(t('局域网启动')).id('linux-web-lan').attributeModifier(Btn.tonalSmall).onClick(() => this.start(true))
        }.enabled(this.writable && !!this.script.source.trim() && !this.checking)
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
