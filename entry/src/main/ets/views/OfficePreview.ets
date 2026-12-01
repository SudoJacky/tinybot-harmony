import { ShuffleLoader } from '../common/ShuffleLoader';
import { AppearanceStyle } from '../common/AppearanceStyle';
import { Motion } from '../common/Theme';
import { webview } from '@kit.ArkWeb';
import { t } from '../model/I18n';
import { Diagnostics } from '../model/Diagnostics';
import { FileAnnotation, fileAnnotationLabel, FileAnnotationTarget, SlideBounds, SlideInsert } from '../model/FileAnnotation';
import { Banner } from '../common/Widgets';

const HOST = 'resource://rawfile/office/preview.html';
const CHUNK_SIZE = 192 * 1024;

export interface OfficePreviewSource {
  path: string;
  threadId: string;
  format: string;
  encoded: string;
  version: string;
}

interface OfficePreviewEvent {
  type: string;
  message?: string;
}

interface OfficePreviewAnnotation {
  target: FileAnnotationTarget;
  comment: string;
}

interface OfficeAnnotationMark {
  number: number;
  label: string;
  location: string;
  comment: string;
  slide?: number;
  bounds?: SlideBounds;
  insert?: SlideInsert;
}

interface SlideInsertTypes {
  slide: string;
  text: string;
  image: string;
  chart: string;
  shape: string;
  table: string;
}

interface SlideInsertLabels extends SlideInsertTypes {
  bar: string;
  line: string;
  lineChart: string;
  doughnut: string;
  rect: string;
  ellipse: string;
  rightArrow: string;
}

interface OfficePreviewLabels {
  annotate: string;
  placeholder: string;
  add: string;
  cancel: string;
  close: string;
  previous: string;
  next: string;
  previousRows: string;
  nextRows: string;
  previousColumns: string;
  nextColumns: string;
  thumbnails: string;
  insert: string;
  page: string;
  afterPage: string;
  place: string;
  chooseArea: string;
  toDraft: string;
  asset: string;
  kinds: SlideInsertLabels;
  prompts: SlideInsertTypes;
}

@Component
export struct OfficePreview {
  @StorageProp('tinybot.appearance.style') @Watch('updateTheme') private appearance: AppearanceStyle = new AppearanceStyle();
  @StorageProp('tinybot.appearance.dark') @Watch('updateTheme') private dark: boolean = false;
  source: OfficePreviewSource = { path: '', threadId: '', format: '', encoded: '', version: '' };
  @Prop @Watch('updateMarks') annotations: FileAnnotation[] = [];
  @Prop @Watch('updateAssets') imagePaths: string[] = [];
  onAnnotation: (target: FileAnnotationTarget, comment: string) => Promise<void> = async () => {};
  onReview?: (result: string, error?: Error) => void = undefined;
  @State private error: string = '';
  @State private ready: boolean = false;
  private controller: webview.WebviewController = new webview.WebviewController();
  private mounted: boolean = false;
  private loading: boolean = false;
  private timer: number = -1;

  aboutToAppear(): void {
    this.mounted = true;
    this.timer = setTimeout(() => this.fail('startup_timeout', new Error(t('Office 预览加载超时。'))), 30000);
  }

  aboutToDisappear(): void {
    this.mounted = false;
    clearTimeout(this.timer);
  }

  private fail(event: string, error: Error): void {
    if (!this.mounted) { return; }
    clearTimeout(this.timer);
    this.error = error.message;
    Diagnostics.log('error', 'office_preview', event, { format: this.source.format }, error);
    this.onReview?.('', error);
  }

  private async load(): Promise<void> {
    if (!this.mounted || this.loading) { return; }
    this.loading = true;
    try {
      for (let offset = 0; offset < this.source.encoded.length && this.mounted; offset += CHUNK_SIZE) {
        const chunk = this.source.encoded.slice(offset, offset + CHUNK_SIZE);
        await this.controller.runJavaScript('window.appendOfficeBytes(' + JSON.stringify(chunk) + ')');
      }
      if (!this.mounted) { return; }
      if (this.onReview) {
        await this.controller.runJavaScript('window.reviewOfficeSlides(); void 0');
        return;
      }
      const labels: OfficePreviewLabels = { annotate: t('批注'), placeholder: t('描述修改或提出问题…'),
        add: t('添加批注'), cancel: t('取消'), close: t('关闭'), previous: t('上一页'), next: t('下一页'),
        previousRows: t('前 100 行'), nextRows: t('后 100 行'), previousColumns: t('向左 24 列'), nextColumns: t('向右 24 列'),
        thumbnails: t('幻灯片缩略图'), insert: t('插入'), page: t('第 {0} 页', ['{0}']),
        afterPage: t('在第 {0} 页后插入新页', ['{0}']), place: t('调整位置'), chooseArea: t('点选位置或拖框'),
        toDraft: t('加入消息'), asset: t('工作区图片路径（可选）'),
        prompts: { slide: t('这一页要讲什么？'), text: t('写下原文，或描述想表达的重点…'),
          image: t('想放什么图片，怎么裁切？'), chart: t('图表要说明什么？数据来自哪里？'),
          shape: t('要标出或连接哪些内容？'), table: t('想比较哪些内容？数据来自哪里？') },
        kinds: { slide: t('新页'), text: t('文字'), image: t('图片'), chart: t('图表'), shape: t('形状'), table: t('表格'),
          bar: t('柱状图'), line: t('线条'), lineChart: t('折线图'), doughnut: t('环形图'),
          rect: t('矩形'), ellipse: t('椭圆'), rightArrow: t('右箭头') } };
      await this.controller.runJavaScript('window.renderOffice(' + JSON.stringify(this.source.format) + ',' + JSON.stringify(labels) + ')');
    } catch (error) { this.fail('load_failed', error as Error); }
  }

  private async updateMarks(): Promise<void> {
    if (!this.mounted || !this.ready) { return; }
    const marks: OfficeAnnotationMark[] = [];
    this.annotations.forEach((item, index) => {
      if (item.path === this.source.path && item.version === this.source.version) {
        marks.push({ number: index + 1, label: fileAnnotationLabel(item), location: item.location, comment: item.comment,
          slide: item.slide, bounds: item.bounds, insert: item.insert });
      }
    });
    try { await this.controller.runJavaScript('window.updateOfficeAnnotations(' + JSON.stringify(marks) + ')'); }
    catch (error) { this.fail('update_annotations_failed', error as Error); }
  }

  private async updateAssets(): Promise<void> {
    if (!this.ready || !this.mounted || this.source.format !== 'pptx') { return; }
    try { await this.controller.runJavaScript('window.updateOfficeImages(' + JSON.stringify(this.imagePaths) + ')'); }
    catch (error) { this.fail('update_images_failed', error as Error); }
  }

  private async updateTheme(): Promise<void> {
    if (!this.ready || !this.mounted || this.source.format !== 'pptx') { return; }
    const colors = [this.appearance.accent, this.appearance.onAccent, this.appearance.accentContainer, this.appearance.onAccentContainer];
    try {
      await this.controller.runJavaScript('window.updateSlideTheme(' + this.dark + ',' + JSON.stringify(colors) + ')');
    } catch (error) { this.fail('update_theme_failed', error as Error); }
  }

  private async receive(title: string): Promise<void> {
    if (!this.mounted || !title.startsWith('office:')) { return; }
    try {
      const event = JSON.parse(title.slice(7)) as OfficePreviewEvent;
      if (event.type === 'review' && this.onReview) {
        clearTimeout(this.timer);
        const result = await this.controller.runJavaScriptExt('window.getOfficeReview()');
        if (!this.mounted) { return; }
        if (result.getType() !== webview.JsMessageType.STRING) { throw new Error('Missing PowerPoint layout review result.'); }
        this.onReview(JSON.parse(result.getString()) as string);
      } else if (event.type === 'ready') {
        clearTimeout(this.timer);
        this.ready = true;
        await this.updateTheme();
        await this.updateMarks();
        await this.updateAssets();
      } else if (event.type === 'error') {
        this.fail('render_failed', new Error(event.message || t('无法渲染 Office 文件。')));
      } else if (event.type === 'annotation' && this.ready) {
        let saved = false;
        try {
          const result = await this.controller.runJavaScriptExt('window.getOfficeAnnotation()');
          if (!this.mounted) { return; }
          if (result.getType() !== webview.JsMessageType.STRING) { throw new Error(t('当前无法保存批注。')); }
          const encoded = JSON.parse(result.getString()) as string;
          const annotation = JSON.parse(encoded) as OfficePreviewAnnotation;
          await this.onAnnotation(annotation.target, annotation.comment);
          saved = true;
        }
        catch (error) {
          if (!this.mounted) { return; }
          this.getUIContext().getPromptAction().showToast({ message: (error as Error).message });
          Diagnostics.log('warn', 'office_preview', 'annotation_failed', { format: this.source.format }, error as Error);
        }
        if (this.mounted) { await this.controller.runJavaScript('window.ackOfficeAnnotation(' + saved + ')'); }
      }
    } catch (error) { this.fail('invalid_view_event', error as Error); }
  }

  build() {
    Column() {
      if (this.error) { Banner({ text: this.error }).width('100%') }
      else {
        Stack() {
          Web({ src: HOST, controller: this.controller }).width('100%').height('100%')
            .minFontSize(this.source.format === 'pptx' ? 1 : 8)
            .minLogicalFontSize(this.source.format === 'pptx' ? 1 : 8)
            .javaScriptAccess(true).domStorageAccess(false).databaseAccess(false).fileAccess(false)
            .onlineImageAccess(false).blockNetwork(true).multiWindowAccess(false)
            .onLoadIntercept((event) => event.data.isMainFrame() && (this.loading || event.data.getRequestUrl() !== HOST))
            .onPageEnd(() => { this.load(); })
            .onTitleReceive((event) => { this.receive(event.title); })
            .onPermissionRequest((event) => event.request.deny())
            .onErrorReceive((event) => {
              if (event.request.isMainFrame()) { this.fail('page_failed', new Error(event.error.getErrorInfo())); }
            })
            .onRenderExited(() => this.fail('process_exited', new Error(t('无法渲染 Office 文件。'))))
          if (!this.ready && !this.onReview) {
            Stack() { ShuffleLoader({ diameter: 28, label: t('等待中') }) }
              .width('100%').height('100%').backgroundColor($r('app.color.surface'))
              .hitTestBehavior(HitTestMode.Block).transition(Motion.loadingExit)
          }
        }.width('100%').layoutWeight(1)
      }
    }.width('100%').height('100%')
  }
}
