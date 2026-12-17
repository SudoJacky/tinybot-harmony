import { webview } from '@kit.ArkWeb';
import { IS_PC } from '../common/DeviceForm';
import { t } from '../model/I18n';
import { LinuxInk } from './LinuxSource';

const PREVIEW_ORIGIN: string = 'https://tinybot-linux.invalid/';

// A user page has its own controller and no bridge to the terminal or the app.
// Only a live service matched to this conversation and workspace gets network access.
@Component
export struct LinuxWebPreview {
  @Prop address: string = '';
  @Prop html: string = '';
  @State private error: string = '';
  @State private logs: string = '';
  @State private failed: boolean = false;
  @State private expanded: boolean = false;
  @State private loading: boolean = true;
  private buffered: string = '';
  private timer: number = -1;
  private dataPending: boolean = false;
  private controller: webview.WebviewController = new webview.WebviewController();
  onFocusChange: (focused: boolean) => void = () => {};

  aboutToDisappear(): void { clearTimeout(this.timer); this.onFocusChange(false); }

  private attached(): void {
    if (this.address || !this.html) { return; }
    try {
      this.dataPending = true;
      this.controller.loadData(this.html, 'text/html', 'UTF-8', PREVIEW_ORIGIN, PREVIEW_ORIGIN);
    } catch (error) { this.error = (error as Error).message; }
  }

  private intercept(request: WebResourceRequest): boolean {
    const url = request.getRequestUrl();
    if (url === 'about:blank' || url === 'about:srcdoc') { return false; }
    if (!request.isMainFrame() && (url.startsWith('data:') || url.startsWith('blob:'))) { return false; }
    if (this.address) { return !url.startsWith(this.address); }
    if (this.dataPending && request.isMainFrame() && url.startsWith('data:text/html')) {
      this.dataPending = false;
      return false;
    }
    return url !== PREVIEW_ORIGIN;
  }

  private log(line: string, error: boolean): void {
    if (error && !this.failed) { this.failed = true; this.expanded = true; }
    this.buffered = (this.buffered + line.slice(0, 2048) + '\n').slice(-16384);
    if (this.timer !== -1) { return; }
    this.timer = setTimeout(() => {
      this.logs = (this.logs + this.buffered).slice(-16384);
      this.buffered = '';
      this.timer = -1;
    }, 150);
  }

  build() {
    Column() {
      if (this.error) {
        Text(this.error).id('linux-page-error').fontSize(14).fontColor('#FFB4AB').padding(16)
          .copyOption(CopyOptions.LocalDevice).layoutWeight(1)
      } else {
        Stack() {
          Web({ src: this.address, controller: this.controller, incognitoMode: true })
            .id('linux-page-preview').width('100%').height('100%').backgroundColor(Color.White)
            .onPageEnd(() => { this.loading = false; })
            .javaScriptAccess(true).domStorageAccess(false).databaseAccess(false).fileAccess(false)
            .geolocationAccess(false).multiWindowAccess(false).cacheMode(CacheMode.None)
            .onlineImageAccess(!!this.address).blockNetwork(!this.address)
            .onFocus(() => this.onFocusChange(true)).onBlur(() => this.onFocusChange(false))
            .onControllerAttached(() => this.attached())
            .onLoadIntercept((event) => this.intercept(event.data))
            .onShowFileSelector((event) => { event.result.handleFileList([]); return true; })
            .onPermissionRequest((event) => event.request.deny())
            .onErrorReceive((event) => {
              if (event.request.isMainFrame()) { this.error = event.error.getErrorInfo(); }
              else {
                const url = event.request.getRequestUrl();
                const origin = this.address || PREVIEW_ORIGIN;
                const resource = url.startsWith(origin) ? '/' + url.slice(origin.length).split(/[?#]/, 1)[0].slice(0, 160) :
                  url.split(':', 1)[0].slice(0, 16);
                this.log(resource + ' · ' + event.error.getErrorInfo(), true);
              }
            })
            .onRenderExited(() => { this.error = t('交互内容渲染进程已退出，请重试。'); })
            .onConsole((event) => {
              const message = event.message;
              this.log(message.getLineNumber() + ' · ' + message.getMessage(), message.getMessageLevel() === MessageLevel.Error);
              return true;
            })
          if (this.loading) {
            LoadingProgress().width(32).height(32).hitTestBehavior(HitTestMode.None)
              .accessibilityText(t('正在加载网页'))
          }
        }.width('100%').layoutWeight(1)
      }
      if (this.logs) {
        Button((this.expanded ? '▾ ' : '▸ ') + t('网页控制台')).id('linux-page-console')
          .type(ButtonType.Normal).width('100%').height(IS_PC ? 32 : 40).align(Alignment.Start)
          .fontSize(13).fontColor(this.failed ? '#FFB4AB' : LinuxInk.mint).backgroundColor(LinuxInk.bar)
          .onClick(() => { this.expanded = !this.expanded; })
        if (this.expanded) {
          Scroll() {
            Text(this.logs).fontFamily('monospace').width('100%').fontSize(12).lineHeight(18).fontColor(LinuxInk.text)
              .padding(10).copyOption(CopyOptions.LocalDevice).wordBreak(WordBreak.BREAK_ALL)
          }.width('100%').constraintSize({ maxHeight: '32%' }).align(Alignment.TopStart)
        }
      }
    }.width('100%').height('100%').backgroundColor(LinuxInk.canvas)
  }
}
