import { common } from '@kit.AbilityKit';
import { pasteboard } from '@kit.BasicServicesKit';
import { AppearanceStyle } from '../common/AppearanceStyle';
import { IS_PC } from '../common/DeviceForm';
import { Btn, Font, Radius, Space } from '../common/Theme';
import { IconButton, Segmented } from '../common/Widgets';
import { t } from '../model/I18n';
import { Diagnostics } from '../model/Diagnostics';
import { LinuxWebOptions, validWebPort, webOptions, webUrl, WEB_LOOPBACK } from '../services/LinuxWeb';
import { linuxRuntime, LinuxRuntimeSnapshot } from '../services/LinuxRuntime';
import { LinuxScript } from '../viewmodel/LinuxScript';
import { LinuxNetworkSwitch } from './LinuxNetworkSwitch';

@Component
export struct LinuxWebLink {
  @Prop url: string = '';
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();

  private async open(): Promise<void> {
    const prompt = this.getUIContext().getPromptAction();
    const runtime = linuxRuntime.snapshot();
    if (!this.url || this.url !== runtime.webAddress || runtime.stopping || runtime.fault) {
      prompt.showToast({ message: t('Web 应用已停止。') });
      return;
    }
    try {
      await (this.getUIContext().getHostContext() as common.UIAbilityContext)
        .startAbility({ action: 'ohos.want.action.viewData', uri: this.url });
    } catch (error) {
      Diagnostics.log('warn', 'linux-web', 'open_link_failed', {}, error as Error);
      prompt.showToast({ message: t('无法打开链接，可复制后在浏览器中打开。') });
    }
  }

  private async copy(): Promise<void> {
    const prompt = this.getUIContext().getPromptAction();
    try {
      await pasteboard.getSystemPasteboard().setData(pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, this.url));
      prompt.showToast({ message: t('已复制') });
    } catch (error) { prompt.showToast({ message: t('复制失败：') + (error as Error).message }); }
  }

  build() {
    Row({ space: 4 }) {
      Button() {
        Row({ space: Space.xs }) {
          Text(this.url.replace(/^http:\/\//, '').replace(/\/$/, '')).id('linux-web-url')
            .fontFamily(this.appearance.fontFamily).minFontSize(11).maxFontSize(14)
            .fontColor(this.appearance.onAccentContainer).layoutWeight(1).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          SymbolGlyph($r('sys.symbol.arrow_up_right')).fontSize(14).fontColor([this.appearance.onAccentContainer])
        }.width('100%')
      }.id('linux-web-open').type(ButtonType.Normal).backgroundColor(Color.Transparent).layoutWeight(1)
        .padding({ left: 12, right: 4, top: 6, bottom: 6 }).constraintSize({ minHeight: IS_PC ? 36 : 44 })
        .accessibilityText(t('打开浏览器') + ' ' + this.url).accessibilityDescription(t('Web 应用运行中'))
        .onClick(() => this.open())
      IconButton({ icon: $r('sys.symbol.rectangle_on_rectangle'), label: t('复制链接'), compId: 'linux-web-copy',
        iconSize: 17, diameter: IS_PC ? 32 : 44, ghost: true, tint: this.appearance.onAccentContainer, onTap: () => this.copy() })
    }.width('100%').backgroundColor(this.appearance.accentContainer).borderRadius(Radius.md)
  }
}

@Component
export struct LinuxWebPanel {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @ObjectLink script: LinuxScript;
  @Prop writable: boolean = false;
  @Prop showBack: boolean = false;
  @State private lan: boolean = false;
  @State private advanced: boolean = false;
  @State private checking: boolean = false;
  @State private runtime: LinuxRuntimeSnapshot = linuxRuntime.snapshot();
  onStart: (options: LinuxWebOptions) => void = () => {};
  onBack: () => void = () => {};
  onManage: () => void = () => {};
  onFocusChange: (focused: boolean) => void = () => {};
  private visible: boolean = false;
  private unsubscribe?: () => void;

  aboutToAppear(): void {
    this.visible = true;
    this.advanced = !this.portsValid();
    this.runtime = linuxRuntime.snapshot();
    this.unsubscribe = linuxRuntime.subscribe(() => { this.runtime = linuxRuntime.snapshot(); });
  }

  aboutToDisappear(): void {
    this.visible = false;
    this.unsubscribe?.();
    this.onFocusChange(false);
  }

  private async start(lan: boolean): Promise<void> {
    if (!this.writable || this.checking) { return; }
    this.checking = true;
    this.script.error = '';
    try {
      const job = this.script.job();
      const directory = this.script.autoDirectory();
      if (lan && !this.runtime.settings.allowNetwork) { throw new Error(t('局域网分享需要开启沙盒联网。')); }
      if (job.outputPath || job.outputPaths) { throw new Error(t('Web 应用仅支持独立脚本和输入文件。')); }
      const options = await webOptions(this.script.webHost, this.script.webGuest, lan);
      if (!this.visible || !this.writable) { return; }
      if (lan) {
        const approved = await new Promise<boolean>((resolve) => {
          this.getUIContext().showAlertDialog({ systemMaterial: this.appearance.surface, title: t('允许局域网访问？'),
            message: webUrl(options) + (directory ? '\n' + t('自动导入项目文件') + ' ' + directory + '/' : '') +
              '\n\n' + t('同一网络的其他设备可访问此服务。连接未加密，Tinybot 不提供登录保护。仅在可信网络上分享。'),
            primaryButton: { value: t('取消'), action: () => resolve(false) }, cancel: () => resolve(false),
            secondaryButton: { value: t('仅本次允许'), action: () => resolve(true) } });
        });
        if (!approved || !this.visible || !this.writable) { return; }
      }
      if (String(options.hostPort) !== this.script.webHost || String(options.guestPort) !== this.script.webGuest ||
        directory !== this.script.autoDirectory() || JSON.stringify(this.script.job()) !== JSON.stringify(job)) {
        throw new Error(t('脚本已更改，请重新确认。'));
      }
      this.onStart(options);
    } catch (error) { this.script.error = (error as Error).message; }
    finally { this.checking = false; }
  }

  private blocked(): string {
    if (!this.runtime.available || !this.runtime.settings.enabled || this.runtime.fault) {
      return this.runtime.fault || t('Linux 沙盒不可用或已停用。');
    }
    if (this.runtime.running || this.runtime.queued.length) { return t('Web 应用需要独占任务通道，请先停止当前任务。'); }
    return '';
  }

  private portsValid(): boolean {
    return validWebPort(this.script.webHost) && validWebPort(this.script.webGuest);
  }

  @Builder
  private port(host: boolean) {
    Column({ space: Space.sm }) {
      Text(host ? t('访问端口') : t('Linux 端口')).fontFamily(this.appearance.fontFamily)
        .fontColor($r('app.color.text_primary')).fontWeight(FontWeight.Medium).fontSize(Font.small)
      TextInput({ text: host ? this.script.webHost : this.script.webGuest })
        .id(host ? 'linux-web-host-port' : 'linux-web-guest-port')
        .type(InputType.Number).maxLength(5).enabled(this.writable && !this.checking)
        .fontFamily('monospace').fontSize(19).textAlign(TextAlign.Center).height(IS_PC ? 40 : 48)
        .backgroundColor($r('app.color.surface_variant')).fontColor($r('app.color.text_primary'))
        .caretColor(this.appearance.accent)
        .border({ width: 1, radius: Radius.md, color: validWebPort(host ? this.script.webHost : this.script.webGuest) ?
          Color.Transparent : $r('app.color.danger') })
        .accessibilityText(host ? t('访问端口') : t('Linux 端口'))
        .onFocus(() => this.onFocusChange(true)).onBlur(() => this.onFocusChange(false))
        .onChange((value: string) => {
          if (host) { this.script.webHost = value; } else { this.script.webGuest = value; }
          this.script.error = '';
        })
    }.layoutWeight(1)
  }

  @Builder
  private forwarding() {
    Column({ space: Space.md }) {
      Row({ space: Space.md }) {
        this.port(true)
        SymbolGlyph($r('sys.symbol.arrow_right')).fontSize(19).fontColor([$r('app.color.text_secondary')])
          .margin({ top: 24 }).accessibilityLevel('no')
        this.port(false)
      }.width('100%')
      if (!this.portsValid()) {
        Text(t('端口必须是 1024 到 65535 之间的整数。')).id('linux-web-port-error')
          .fontSize(Font.caption).fontFamily(this.appearance.fontFamily).fontColor($r('app.color.danger'))
      }
      if (this.script.language !== 'tsx') {
        Text(t('服务需监听 0.0.0.0:$PORT。')).width('100%').fontFamily(this.appearance.fontFamily)
          .fontSize(Font.caption).fontColor($r('app.color.text_secondary'))
      }
    }.width('100%').padding({ bottom: Space.sm })
  }

  @Builder
  private network() {
    LinuxNetworkSwitch({ online: this.runtime.settings.allowNetwork, compId: 'linux-web-network',
      subtitle: this.lan ? (this.runtime.settings.allowNetwork ? t('启动前将确认当前局域网地址') :
        t('局域网分享需要开启沙盒联网。')) : '',
      locked: !this.writable || this.checking || this.runtime.saving || !!this.runtime.running || this.runtime.starting,
      onError: (message: string) => { this.script.error = message; } })
  }

  @Builder
  private scope() {
    Column({ space: Space.sm }) {
      Segmented({ options: [t('仅本机'), t('局域网')], selected: this.lan ? 1 : 0, controlHeight: IS_PC ? 34 : 44,
        optionIds: ['linux-web-scope-local', 'linux-web-scope-lan'], compIdPrefix: 'linux-web-scope', minLabelSize: 11,
        onSelect: (index: number) => {
          this.getUIContext().getFocusController().clearFocus();
          this.lan = index === 1;
          this.script.error = '';
        } }).enabled(!this.checking)
      if (!this.lan) {
        Column({ space: Space.xs }) {
          Text('http://' + WEB_LOOPBACK + ':' + (validWebPort(this.script.webHost) ? this.script.webHost : '…') + '/')
            .id('linux-web-target').fontSize(16).fontFamily('monospace').fontColor(this.appearance.accent)
          Text(this.runtime.settings.allowNetwork ? t('沙盒已联网，网页可使用设备网络。') : t('沙盒已断网，网页仍可使用设备网络。'))
            .fontFamily(this.appearance.fontFamily).fontSize(Font.caption).fontColor($r('app.color.text_secondary'))
        }.width('100%').padding({ top: Space.md, bottom: Space.md })
      }
      if (this.runtime.ready && this.runtime.settings.enabled && !this.runtime.fault && this.lan) {
        this.network()
      }
      Divider().strokeWidth(0.5).color($r('app.color.divider'))
      Button() {
        Row({ space: Space.sm }) {
          Text(t('文件和参数')).fontFamily(this.appearance.fontFamily).fontSize(Font.small)
            .fontColor($r('app.color.text_primary')).layoutWeight(1)
          Text(this.script.autoDirectory() ? t('自动导入 {0}', [this.script.autoDirectory() + '/']) :
            this.script.inputs.trim() ? t('{0} 个输入文件', [this.script.inputFiles().length]) : t('添加文件'))
            .fontSize(13).fontColor(this.appearance.accent).constraintSize({ maxWidth: '60%' })
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).ellipsisMode(EllipsisMode.CENTER)
          SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(12).fontColor([$r('app.color.text_secondary')])
        }.width('100%')
      }.id('linux-web-files').type(ButtonType.Normal).width('100%').backgroundColor(Color.Transparent)
        .borderRadius(Radius.sm).height(IS_PC ? 38 : 44).padding({ left: 4, right: 4 })
        .enabled(!this.checking).onClick(() => { this.script.error = ''; this.script.section = 'web-files'; })
      Divider().strokeWidth(0.5).color($r('app.color.divider'))
      Button() {
        Row({ space: Space.sm }) {
          Text(this.lan ? t('端口设置') : t('端口与联网')).fontFamily(this.appearance.fontFamily)
            .fontSize(Font.small).fontColor($r('app.color.text_primary')).layoutWeight(1)
          Text((this.script.webHost || '…') + ' → ' + (this.script.webGuest || '…')).fontFamily('monospace')
            .fontSize(13).fontColor(this.portsValid() ? $r('app.color.text_secondary') : $r('app.color.danger'))
          SymbolGlyph(this.advanced ? $r('sys.symbol.chevron_down') : $r('sys.symbol.chevron_right'))
            .fontSize(12).fontColor([$r('app.color.text_secondary')])
        }.width('100%')
      }.id('linux-web-advanced').type(ButtonType.Normal).width('100%').backgroundColor(Color.Transparent)
        .borderRadius(Radius.sm).height(IS_PC ? 38 : 44).padding({ left: 4, right: 4 })
        .enabled(!this.checking).accessibilitySelected(this.advanced)
        .onClick(() => { this.getUIContext().getFocusController().clearFocus(); this.advanced = !this.advanced; })
      if (this.advanced) {
        this.forwarding()
        if (!this.lan && this.runtime.ready && this.runtime.settings.enabled && !this.runtime.fault) {
          this.network()
        }
      } else if (!this.portsValid()) {
        Text(t('端口必须是 1024 到 65535 之间的整数。')).id('linux-web-port-error')
          .fontSize(Font.caption).fontColor($r('app.color.danger'))
      }
      if (this.script.outputs.trim() || this.script.invalidConfig()) {
        Text(this.script.outputs.trim() ? t('请在「文件和参数」中清空输出文件后再启动。') :
          this.script.configError('inputs') || this.script.configError('args')).fontSize(Font.small).fontColor($r('app.color.danger'))
      } else if (this.blocked() && this.runtime.running?.kind !== 'web') {
        Text(this.blocked()).id('linux-web-blocked').width('100%').fontFamily(this.appearance.fontFamily)
          .fontSize(Font.small).lineHeight(21).fontColor($r('app.color.text_secondary'))
        Button(t('沙盒管理')).id('linux-web-manage').attributeModifier(Btn.tonal).width('100%').onClick(this.onManage)
      } else if (!this.script.source.trim()) {
        Button(t('返回代码')).id('linux-web-edit').attributeModifier(Btn.tonal).width('100%').onClick(this.onBack)
      } else {
        Button(this.lan ? t('局域网启动') : t('仅本机启动')).id(this.lan ? 'linux-web-lan' : 'linux-web-local')
          .attributeModifier(Btn.primary).width('100%')
          .enabled(this.writable && !this.checking && this.portsValid() && !this.blocked() && !this.runtime.saving &&
            (!this.lan || this.runtime.settings.allowNetwork))
          .onClick(() => { this.getUIContext().getFocusController().clearFocus(); this.start(this.lan); })
      }
    }.width('100%').padding(Space.lg).backgroundColor($r('app.color.surface')).borderRadius(Radius.lg)
  }

  build() {
    Column({ space: Space.md }) {
      Row({ space: Space.sm }) {
        if (this.showBack) {
          IconButton({ chevron: 'left', label: t('返回代码'), compId: 'linux-web-back', ghost: true,
            diameter: IS_PC ? 32 : 44, onTap: this.onBack })
        }
        Text(t('Web 应用')).fontFamily(this.appearance.fontFamily).fontSize(Font.title)
          .fontWeight(FontWeight.Medium).fontColor($r('app.color.text_primary')).layoutWeight(1)
        if (!this.script.source && !this.script.outputs.trim() && this.writable) {
          Button(t('插入示例')).id('linux-web-example').attributeModifier(Btn.tonal).onClick(() => this.script.insertWebExample(this.script.language === 'javascript' ?
            'server.js' : this.script.language === 'tsx' ? 'palette.tsx' : 'server.py'))
        } else if (this.script.source.trim()) {
          Text(this.script.destination()).accessibilityText(this.script.destination())
            .fontSize(13).fontFamily('monospace').fontColor($r('app.color.text_secondary'))
            .maxLines(1).ellipsisMode(EllipsisMode.CENTER).textOverflow({ overflow: TextOverflow.Ellipsis }).constraintSize({ maxWidth: '58%' })
        }
      }.width('100%').constraintSize({ minHeight: IS_PC ? 32 : 44 }).padding({ left: this.showBack ? 0 : Space.sm, right: Space.sm })
      this.scope()
    }.width('100%').constraintSize({ maxWidth: 560 }).padding({ bottom: Space.lg })
  }
}
