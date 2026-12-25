import { showNotice } from '../common/Toast';
import { ShuffleLoader } from '../common/ShuffleLoader';
import { AppearanceStyle } from '../common/AppearanceStyle';
import { ColorPalette } from '../common/ColorPalette';
import { IS_PC } from '../common/DeviceForm';
import { Font, Motion, Radius, Space, Styles } from '../common/Theme';
import lazy { webview } from '@kit.ArkWeb';
import { util } from '@kit.ArkTS';
import { t } from '../model/I18n';
import { Diagnostics } from '../model/Diagnostics';
import { Attachment } from '../model/Productivity';
import { FileAnnotation, FileAnnotationInput, fileAnnotationLabel, FileAnnotationTarget, MAX_FILE_ANNOTATIONS,
  SlideBounds, SlideFocusRequest, SlideInsert } from '../model/FileAnnotation';
import { Cancellation } from '../services/Cancellation';
import { PresentationImage } from '../services/PresentationImage';
import { Attachments } from '../services/Attachments';
import { MAX_PRESENTATION_BYTES } from '../services/OfficeLayoutReview';
import { capturePaintedWebSurface, WIDGET_PAINT_STRIP } from '../services/WidgetSurface';
import { noticeBanner } from '../common/Widgets';

const HOST = 'resource://rawfile/office/preview.html';
const CHUNK_SIZE = 192 * 1024;
const SLIDE_TRANSPORT_CHUNK = 96 * 1024;

export interface OfficePreviewSource {
  path: string;
  threadId: string;
  format: string;
  encoded: string;
  version: string;
}

export interface OfficeSlideAssetRequest {
  kind?: string;
  prompt?: string;
  aspect?: number;
}

export interface OfficeFileVersion {
  path: string;
  version: string;
}

interface OfficePreviewEvent extends OfficeSlideAssetRequest {
  type: string;
  message?: string;
  dirty?: boolean;
  length?: number;
  label?: string;
  value?: string;
  widthRatio?: number;
  heightRatio?: number;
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
  slideId?: string;
  objectId?: string;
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
  editor: Record<string, string>;
}

function editorLabels(): Record<string, string> {
  return {
    'saveQueueShort': t('保存并加入'), 'copyQueueShort': t('另存并加入'),
    'zoomSlide': t('放大幻灯片'), 'fitSlide': t('适应窗口'),
    'duplicateObject': t('复制元素'), 'deleteObject': t('删除元素'), 'protectedObject': t('这个元素关联了连接线或动画，请先在原文稿中解除关联。'),
    'unsupportedCopy': t('暂不支持复制这个元素。'),
    'inDraft': t('已加入'), 'needsReview': t('待核对'),
    'draftCheck': t('核对消息草稿'), 'draftOld': t('草稿中有 {0} 条批注引用了旧版'), 'draftMoved': t('更新至当前版本'),
    'draftSave': t('保存后核对'), 'draftMissing': t('找不到原目标，请在消息草稿中移除这条批注并重新选择。'), 'draftSynced': t('已更新消息草稿'),
    'inspectLayout': t('检查排版'), 'inspectClear': t('未发现明显的排版问题'), 'inspectProgress': t('已检查 {0} / {1} 页'),
    'inspectOff': t('超出页面'), 'inspectText': t('文字超出文本框'), 'inspectTable': t('内容超出表格'), 'inspectSmall': t('正文字号偏小'),
    'inspectOverlap': t('内容可能重叠'), 'inspectComment': t('转为批注'), 'inspectFocus': t('查看位置'),
    'inspectImage': t('图片无法显示'), 'writeTitle': t('添加标题'), 'composePage': t('和助手一起写'),
    'pagePrompt': t('想在这页讲什么？可以写下主题、要点或参考文件。'),
    'cellLimit': t('每个单元格最多 5000 个字符。'), 'dataEditFailed': t('未能应用数据，请检查表格内容。'),
    'finishBackground': t('请先应用或取消背景预览。'),
    'directInsert': t('直接插入'), 'askInsert': t('交给助手'), 'insertionMode': t('插入方式'), 'saveAndQueue': t('保存并加入消息'),
    'copyAndQueue': t('另存副本并加入消息'), 'editData': t('编辑数据'), 'chartTitle': t('图表标题'), 'chartLegend': t('显示图例'),
    'category': t('类别'), 'series': t('系列'), 'addRow': t('添加行'), 'removeRow': t('移除末行'), 'addColumn': t('添加列'),
    'removeColumn': t('移除末列'), 'chartType': t('图表类型'), 'dataLabel': t('请输入类别和系列名。'),
    'numberRequired': t('请为每个类别填写数字。'), 'doughnutLimit': t('环形图需要一列非负数，至少有一个正数。'),
    'tableLimit': t('表格最多 100 行、32 列。'), 'chartLimit': t('图表最多 30 个类别、6 个系列。'), 'cell': t('第 {0} 行，第 {1} 列'),
    'externalChart': t('仅支持编辑 Tinybot 创建的图表数据。'), 'complexTable': t('暂不支持编辑含合并单元格或字段的表格。'),
    'chartPreview': t('图表预览'), 'invalidPaste': t('请粘贴行列数一致的数据。'),
    'thisPage': t('本页'), 'wholeDeck': t('全稿'), 'openComments': t('待处理'), 'resolved': t('已解决'),
    'selectedComments': t('已选'), 'scope': t('批注范围'), 'status': t('批注状态'), 'selectAllComments': t('全选待处理批注'),
    'showAllComments': t('查看本页所有批注'), 'noOpenComments': t('没有待处理的批注'), 'noResolvedComments': t('没有已解决的批注'),
    'queueLimit': t('消息草稿还可加入 {0} 条批注。'),
    'format': t('格式与样式'), 'formatSelection': t('设置所选元素格式'), 'comments': t('批注列表'),
    'expandPanel': t('展开编辑面板'), 'collapsePanel': t('缩小编辑面板'), 'save': t('保存'), 'saveCopy': t('保存可编辑副本'),
    'undo': t('撤销'), 'redo': t('重做'), 'move': t('移动'), 'shape': t('形状'), 'position': t('位置和尺寸'),
    'moveSlideEarlier': t('将幻灯片向前移动'), 'moveSlideLater': t('将幻灯片向后移动'),
    'x': t('横向位置（英寸）'), 'y': t('纵向位置（英寸）'), 'w': t('宽度（英寸）'), 'h': t('高度（英寸）'),
    'angle': t('角度'), 'fill': t('填充'), 'noFill': t('无填充'), 'opacity': t('不透明度（%）'), 'border': t('描边'),
    'width': t('宽度'), 'height': t('高度'), 'corners': t('圆角'), 'shadow': t('阴影'), 'color': t('颜色'), 'font': t('字体'),
    'showShadow': t('显示阴影'), 'shadowColor': t('阴影颜色'), 'shadowBlur': t('模糊半径'), 'shadowDistance': t('偏移距离'),
    'shadowOpacity': t('阴影不透明度'), 'shadowDirection': t('阴影方向'),
    'fontSize': t('字号'), 'customFont': t('自定义字体'), 'apply': t('应用'),
    'bold': t('加粗'), 'italic': t('斜体'), 'align': t('对齐'), 'left': t('左'),
    'right': t('右'), 'top': t('上'), 'bottom': t('下'), 'center': t('居中'), 'middle': t('垂直居中'),
    'alignToSlide': t('对齐到幻灯片'), 'mixed': t('多个值'),
    'background': t('幻灯片背景'), 'solid': t('纯色'), 'gradient': t('渐变'), 'gradientType': t('渐变类型'),
    'linearGradient': t('线性'), 'radialGradient': t('径向'), 'gradientStop': t('渐变色标'), 'stopPosition': t('色标位置'),
    'addGradientStop': t('添加色标'), 'removeGradientStop': t('移除色标'),
    'resetBackground': t('恢复主题背景'), 'layers': t('图层'), 'chooseImage': t('选择图片'),
    'layerOrder': t('图层顺序'), 'layerFront': t('移到顶层'), 'layerForward': t('上移一层'),
    'layerBackward': t('下移一层'), 'layerBack': t('移到底层'),
    'linkedImage': t('链接图片未嵌入'), 'imageUnavailable': t('图片加载失败'),
    'generate': t('生成背景图片'), 'imagePrompt': t('描述要生成的背景'),
    'composeBackground': t('生成背景'), 'promptExample': t('例如：柔和的浅绿渐变，中央留白'),
    'generating': t('正在生成背景图片…'), 'loadingImage': t('正在读取图片…'), 'backgroundChanged': t('背景已更改，请重新选择图片。'),
    'cover': t('填满'), 'contain': t('适应'), 'stretch': t('恢复裁切'), 'crop': t('裁切（%）'), 'cropPicture': t('裁切图片'), 'restoreRatio': t('恢复图片比例'),
    'underline': t('下划线'), 'link': t('链接'), 'linkAddress': t('链接地址'),
    'moreFormat': t('更多格式设置'), 'editText': t('编辑文字'), 'textStyle': t('文字样式'), 'strike': t('删除线'),
    'textColor': t('文字颜色'), 'fillColor': t('填充颜色'), 'borderColor': t('边框颜色'), 'borderStyle': t('边框线型'),
    'noBorder': t('移除边框'), 'solidLine': t('实线'), 'dash': t('虚线'), 'dot': t('点线'),
    'justify': t('两端对齐'), 'verticalAlign': t('垂直对齐'),
    'invalidLink': t('请输入有效的网址或邮件链接。'), 'textLimit': t('单个文本框最多可输入 5000 个字符。'),
    'textEditFailed': t('无法应用文字修改。'),
    'addComment': t('添加元素批注'), 'areaComment': t('框选批注'),
    'pageCommentPrompt': t('为本页写批注…'), 'keepPageComment': t('保留本页批注'),
    'missingPage': t('幻灯片已删除'), 'missingElement': t('元素已删除'), 'queueComment': t('选中'),
    'resolve': t('标记已解决'), 'reopen': t('重新打开'), 'edit': t('编辑'), 'delete': t('删除'), 'queued': t('已加入消息草稿'),
    'commentLimit': t('一份演示稿最多保存 500 条批注。'), 'fileLimit': t('文件超出读取上限。'),
    'saving': t('正在保存…'), 'saved': t('已保存')
  };
}

@Component
export struct OfficePreview {
  @StorageProp('tinybot.appearance.style') @Watch('updateTheme') private appearance: AppearanceStyle = new AppearanceStyle();
  @StorageProp('tinybot.appearance.dark') @Watch('updateTheme') private dark: boolean = false;
  source: OfficePreviewSource = { path: '', threadId: '', format: '', encoded: '', version: '' };
  @Prop @Watch('updateMarks') annotations: FileAnnotation[] = [];
  @Prop @Watch('focusSlide') focusRequest: SlideFocusRequest | undefined = undefined;
  @Prop @Watch('updateAssets') imagePaths: string[] = [];
  onAnnotation: (target: FileAnnotationTarget, comment: string) => Promise<void> = async () => {};
  onSlideSave?: (bytes: Uint8Array) => Promise<OfficeFileVersion> = undefined;
  onSlideDirty: (dirty: boolean) => void = () => {};
  onSlideAsset?: (request: OfficeSlideAssetRequest, cancellation: Cancellation) => Promise<PresentationImage | undefined> = undefined;
  onSlideComments?: (items: FileAnnotationInput[]) => Promise<void> = undefined;
  slideCopy: boolean = false;
  onReview?: (result: string, error?: Error) => void = undefined;
  captureSlide?: number = undefined;
  onSlideCapture?: (result: Attachment) => void = undefined;
  @State private error: string = '';
  @State private ready: boolean = false;
  @State private showSlideColor: boolean = false;
  @State private slideColor: string = '#000000';
  @State private slideColorLabel: string = '';
  @State private previewWidth: number = 0;
  private pendingColor: boolean = false;
  private queuedSlideColor: string = '';
  private deliveringSlideColor: boolean = false;
  private colorDelivery: Promise<void> = Promise.resolve();
  private controller: webview.WebviewController = new webview.WebviewController();
  private mounted: boolean = false;
  private loading: boolean = false;
  private timer: number = -1;
  private assetRequest?: Cancellation;
  private savedSlides?: OfficeFileVersion;
  private focusedRequest: number = -1;
  private renderedMarks: string = '';

  aboutToAppear(): void {
    this.mounted = true;
    this.timer = setTimeout(() => this.fail('startup_timeout', new Error(t('Office 预览加载超时。'))), 30000);
  }

  aboutToDisappear(): void {
    this.mounted = false;
    clearTimeout(this.timer);
    this.assetRequest?.cancel();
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
      if (this.captureSlide !== undefined) {
        this.controller.onActive();
        await this.controller.runJavaScript('window.captureOfficeSlide(' + this.captureSlide + ',' + WIDGET_PAINT_STRIP + '); void 0');
        return;
      }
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
          rect: t('矩形'), ellipse: t('椭圆'), rightArrow: t('右箭头') }, editor: editorLabels() };
      await this.controller.runJavaScript('window.renderOffice(' + JSON.stringify(this.source.format) + ',' + JSON.stringify(labels) + ',' +
        this.slideCopy + ',' + IS_PC + ')');
    } catch (error) { this.fail('load_failed', error as Error); }
  }

  private async focusSlide(): Promise<void> {
    const focus = this.focusRequest;
    const source = this.savedSlides ?? this.source;
    if (!this.mounted || !this.ready || !focus || this.source.format !== 'pptx' || focus.requestId === this.focusedRequest ||
      focus.threadId !== this.source.threadId || focus.annotation.path !== source.path) { return; }
    this.focusedRequest = focus.requestId;
    try {
      const status = await this.viewString('window.focusOfficeSlide(' + JSON.stringify(focus.annotation) + ',' +
        (source.version === focus.annotation.version) + ')');
      if (!this.mounted || status === 'ok') { return; }
      const message = status === 'changed' ? t('文稿有变化，已定位到对应页。') :
        status === 'missingObject' ? t('原批注的元素已变化，已打开对应页。') :
          status === 'missingPage' ? t('找不到原批注所在的幻灯片，请检查当前版本。') : t('请先完成当前编辑，再查看批注位置。');
      this.notice(message);
    } catch (error) {
      this.notice(this.slideFailure('focus_slide_failed', error as Error));
    }
  }

  private notice(message: string): void {
    if (!this.mounted) { return; }
    try {
      showNotice(this.getUIContext(), { systemMaterial: this.appearance.surface, message: message });
    } catch (error) {
      Diagnostics.log('warn', 'office_preview', 'notice_failed', { format: this.source.format }, error as Error);
    }
  }

  private async updateMarks(): Promise<void> {
    if (!this.mounted || !this.ready) { return; }
    const source = this.savedSlides ?? this.source;
    const marks: OfficeAnnotationMark[] = [];
    const outdated: FileAnnotation[] = [];
    this.annotations.forEach((item, index) => {
      if (item.path === source.path && item.version === source.version) {
        marks.push({ number: index + 1, label: fileAnnotationLabel(item), location: item.location, comment: item.comment,
          slide: item.slide, slideId: item.slideId, objectId: item.objectId, bounds: item.bounds, insert: item.insert });
      } else if (item.path === source.path && item.kind === 'slide') {
        outdated.push(item);
      }
    });
    const remaining = Math.max(0, MAX_FILE_ANNOTATIONS - this.annotations.length);
    // The chat can refresh while a marker or an editing menu is open.
    const script = 'window.updateOfficeAnnotations(' + JSON.stringify(marks) + ',' + remaining +
      ',' + JSON.stringify(outdated) + ')';
    if (script === this.renderedMarks) { return; }
    this.renderedMarks = script;
    try {
      await this.controller.runJavaScript(script);
    }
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

  private async viewString(script: string): Promise<string> {
    const result = await this.controller.runJavaScriptExt(script);
    if (result.getType() !== webview.JsMessageType.STRING) { throw new Error(t('无法渲染 Office 文件。')); }
    return JSON.parse(result.getString()) as string;
  }

  private slideFailure(event: string, error: Error): string {
    Diagnostics.log('warn', 'office_preview', event, { format: this.source.format }, error);
    return error.message;
  }

  private async saveSlides(length: number): Promise<void> {
    let message = '';
    try {
      if (!this.onSlideSave || !Number.isSafeInteger(length) || length < 22 || length > MAX_PRESENTATION_BYTES) {
        throw new Error(t('当前无法保存演示稿。'));
      }
      const bytes = new Uint8Array(length);
      const base64 = new util.Base64Helper();
      for (let offset = 0; offset < length; offset += SLIDE_TRANSPORT_CHUNK) {
        if (!this.mounted) { return; }
        const chunk = base64.decodeSync(await this.viewString('window.getOfficeSlideSaveChunk(' + offset + ')'));
        if (chunk.length !== Math.min(length - offset, SLIDE_TRANSPORT_CHUNK)) { throw new Error(t('当前无法保存演示稿。')); }
        bytes.set(chunk, offset);
      }
      if (!this.mounted) { return; }
      this.savedSlides = await this.onSlideSave(bytes);
      this.onSlideDirty(false);
      await this.updateMarks();
    } catch (error) { message = this.slideFailure('slide_save_failed', error as Error); }
    if (this.mounted) { await this.controller.runJavaScript('window.ackOfficeSlideSave(' + JSON.stringify(message) + ')'); }
  }

  private async loadSlideAsset(event: OfficeSlideAssetRequest): Promise<void> {
    if (!this.onSlideAsset || this.assetRequest) { return; }
    const cancellation = new Cancellation();
    this.assetRequest = cancellation;
    let mime = '';
    let message = '';
    try {
      const result = await this.onSlideAsset(event, cancellation);
      if (result) {
        mime = result.mime;
        const base64 = new util.Base64Helper();
        for (let offset = 0; offset < result.bytes.length; offset += SLIDE_TRANSPORT_CHUNK) {
          if (!this.mounted) { return; }
          const chunk = base64.encodeToStringSync(result.bytes.subarray(offset, offset + SLIDE_TRANSPORT_CHUNK));
          await this.controller.runJavaScript('window.appendOfficeSlideAsset(' + JSON.stringify(chunk) + ')');
        }
      }
    } catch (error) { message = this.slideFailure('slide_asset_failed', error as Error); }
    finally { this.assetRequest = undefined; }
    if (this.mounted) {
      await this.controller.runJavaScript('window.finishOfficeSlideAsset(' + JSON.stringify(mime) + ',' + JSON.stringify(message) + ')');
    }
  }

  private async queueSlideComments(): Promise<void> {
    let message = '';
    try {
      if (!this.onSlideComments) { throw new Error(t('当前无法保存批注。')); }
      const contents = await this.viewString('window.getOfficeSlideCommentBatch()');
      if (!this.mounted) { return; }
      await this.onSlideComments(JSON.parse(contents) as FileAnnotationInput[]);
    } catch (error) { message = this.slideFailure('slide_comment_batch_failed', error as Error); }
    if (this.mounted) { await this.controller.runJavaScript('window.ackOfficeSlideCommentBatch(' + JSON.stringify(message) + ')'); }
  }

  private openSlideColor(label: string, value: string): void {
    if (this.pendingColor) { return; }
    this.pendingColor = true;
    this.queuedSlideColor = '';
    this.slideColor = /^#[\da-f]{6}$/i.test(value) ? value.toUpperCase() : '#000000';
    this.slideColorLabel = label || t('颜色');
    this.showSlideColor = true;
  }

  private validSlideColor(): boolean { return /^#[\da-f]{6}$/i.test(this.slideColor); }

  private updateSlideColor(value: string): void {
    this.slideColor = value.toUpperCase();
    if (!this.pendingColor || !this.showSlideColor || !this.validSlideColor()) { return; }
    this.queuedSlideColor = this.slideColor;
    if (this.deliveringSlideColor) { return; }
    this.deliveringSlideColor = true;
    this.colorDelivery = this.colorDelivery.then(async () => {
      try {
        while (this.mounted && this.queuedSlideColor) {
          const color = this.queuedSlideColor;
          this.queuedSlideColor = '';
          await this.controller.runJavaScript('window.previewOfficeSlideColor(' + JSON.stringify(color) + ')');
        }
      } catch (error) {
        this.queuedSlideColor = '';
        this.notice(this.slideFailure('slide_color_failed', error as Error));
      } finally {
        this.deliveringSlideColor = false;
      }
    });
  }

  private async colorPickerClosed(): Promise<void> {
    if (!this.pendingColor) { return; }
    try {
      await this.colorDelivery;
      if (this.mounted) { await this.controller.runJavaScript('window.finishOfficeSlideColor("")'); }
    } catch (error) {
      this.notice(this.slideFailure('slide_color_failed', error as Error));
    } finally {
      this.pendingColor = false;
    }
  }

  @Builder
  private slideColorPicker() {
    Column({ space: Space.sm }) {
      ColorPalette({ color: this.slideColor, paletteHeight: 144, onColor: (color: string) => this.updateSlideColor(color) })
      Row({ space: Space.sm }) {
        Circle().width(30).height(30).fill(this.validSlideColor() ? this.slideColor : Color.Transparent)
          .stroke($r('app.color.divider')).strokeWidth(0.5).accessibilityLevel('no')
        TextInput({ text: this.slideColor, placeholder: '#216451' }).fontFamily(this.appearance.fontFamily)
          .fontSize(Font.small).attributeModifier(Styles.input).maxLength(7).layoutWeight(1)
          .accessibilityText(t('颜色代码')).onChange((value: string) => this.updateSlideColor(value))
      }.width('100%')
      if (!this.validSlideColor()) { noticeBanner({ appearance: this.appearance, text: t('请输入 #RRGGBB 格式的颜色代码。') }) }
    }.padding({ left: Space.page, right: Space.page, top: Space.sm, bottom: Space.page }).width('100%')
  }

  private async capturePage(event: OfficePreviewEvent): Promise<void> {
    const widthRatio = event.widthRatio ?? 0;
    const heightRatio = event.heightRatio ?? 0;
    if (!(widthRatio > 0 && widthRatio <= 1 && heightRatio > 0 && heightRatio <= 1)) {
      throw new Error('Invalid PowerPoint screenshot dimensions.');
    }
    const pixel = await capturePaintedWebSurface(this.controller.getSurfaceId(), widthRatio, heightRatio, () => this.mounted);
    try {
      if (!this.mounted) { return; }
      const attachment = await Attachments.savePreview(pixel, 'PowerPoint slide ' + this.captureSlide + '.jpg');
      if (this.mounted) {
        clearTimeout(this.timer);
        this.onSlideCapture?.(attachment);
      }
    } finally { await pixel.release(); }
  }

  private async receive(title: string): Promise<void> {
    if (!this.mounted || !title.startsWith('office:')) { return; }
    try {
      const event = JSON.parse(title.slice(7)) as OfficePreviewEvent;
      if (event.type === 'capture' && this.onSlideCapture && this.captureSlide !== undefined) {
        await this.capturePage(event);
      } else if (event.type === 'review' && this.onReview) {
        clearTimeout(this.timer);
        const result = await this.controller.runJavaScriptExt('window.getOfficeReview()');
        if (!this.mounted) { return; }
        if (result.getType() !== webview.JsMessageType.STRING) { throw new Error('Missing PowerPoint layout review result.'); }
        this.onReview(JSON.parse(result.getString()) as string);
      } else if (event.type === 'ready') {
        clearTimeout(this.timer);
        this.renderedMarks = '';
        this.ready = true;
        await this.updateTheme();
        await this.updateMarks();
        await this.focusSlide();
        await this.updateAssets();
      } else if (event.type === 'error') {
        this.fail('render_failed', new Error(event.message || t('无法渲染 Office 文件。')));
      } else if (this.source.format === 'pptx' && this.ready && event.type === 'slideDirty') {
        this.onSlideDirty(event.dirty === true);
      } else if (this.source.format === 'pptx' && this.ready && event.type === 'slideSave') {
        await this.saveSlides(event.length ?? 0);
      } else if (this.source.format === 'pptx' && this.ready && event.type === 'slideAsset') {
        await this.loadSlideAsset(event);
      } else if (this.source.format === 'pptx' && this.ready && event.type === 'slideColor') {
        this.openSlideColor(event.label ?? '', event.value ?? '');
      } else if (this.source.format === 'pptx' && this.ready && event.type === 'slideCommentBatch') {
        await this.queueSlideComments();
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
          this.notice((error as Error).message);
          Diagnostics.log('warn', 'office_preview', 'annotation_failed', { format: this.source.format }, error as Error);
        }
        if (this.mounted) { await this.controller.runJavaScript('window.ackOfficeAnnotation(' + saved + ')'); }
      }
    } catch (error) { this.fail('invalid_view_event', error as Error); }
  }

  build() {
    Column() {
      if (this.error) { noticeBanner({ appearance: this.appearance, text: this.error }) }
      else {
        Stack() {
          Web({ src: HOST, controller: this.controller,
            renderMode: this.captureSlide === undefined ? undefined : RenderMode.ASYNC_RENDER }).width('100%').height('100%')
            .minFontSize(this.source.format === 'pptx' ? 1 : 8)
            .minLogicalFontSize(this.source.format === 'pptx' ? 1 : 8)
            .javaScriptAccess(true).domStorageAccess(false).databaseAccess(false).fileAccess(false)
            // ArkWeb also gates the PPT editor's local blob images here. Network loads remain blocked.
            .onlineImageAccess(this.source.format === 'pptx').blockNetwork(true).multiWindowAccess(false)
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
          .onAreaChange((_old: Area, area: Area) => { this.previewWidth = Number(area.width); })
          .bindSheet($$this.showSlideColor, this.slideColorPicker(), { radius: Radius.sheet, height: SheetSize.FIT_CONTENT,
            title: { title: this.slideColorLabel }, dragBar: false, showClose: true,
            preferType: this.previewWidth >= 600 ? SheetType.CENTER : SheetType.BOTTOM,
            width: this.previewWidth >= 600 ? 360 : undefined, systemMaterial: this.appearance.surface,
            keyboardAvoidMode: SheetKeyboardAvoidMode.TRANSLATE_AND_RESIZE, onDisappear: () => { this.colorPickerClosed(); } })
      }
    }.width('100%').height('100%')
  }
}
