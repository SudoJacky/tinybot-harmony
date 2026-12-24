import { text } from '@kit.ArkGraphics2D';
import { ConversationSection } from '../model/ConversationExport';
import { ConversationImageStyle, ConversationImageTheme, conversationImageTheme } from '../model/ConversationImageStyle';
import { MarkdownSpan, markdownSpans, markdownSpanKey } from '../model/Markdown';
import { Attachments } from '../services/Attachments';
import { DataViewCard } from './DataViewCard';
import { providerLogo, monochromeProviderLogo } from '../common/ProviderBrand';

export const CONVERSATION_EXPORT_WIDTH = 360;
const BUBBLE_WIDTH_RATIO = 0.88;
const BUBBLE_PADDING = 14;
const ANSWER_INSET = 14;
const EDITORIAL_LATIN_FAMILY = 'TinybotEditorialLatin';
const EDITORIAL_HAN_FAMILY = 'TinybotEditorialHan';
const HAN_TITLE_RUN = /([\u3000-\u303f\u3400-\u9fff\uf900-\ufaff\uff00-\uffef\u{20000}-\u{323af}]+)/u;
let editorialFontsLoaded = false;

export function loadEditorialTitleFonts(): void {
  if (editorialFontsLoaded) { return; }
  const fonts = text.FontCollection.getGlobalInstance();
  fonts.loadFontSync(EDITORIAL_LATIN_FAMILY, $rawfile('fonts/tinybot-editorial-latin.ttf'));
  fonts.loadFontSync(EDITORIAL_HAN_FAMILY, $rawfile('fonts/tinybot-editorial-han.ttf'));
  editorialFontsLoaded = true;
}

// A synchronous, fully expanded export view: no lazy rows, scroll containers,
// deferred Markdown batches, controls, or offscreen visibility placeholders.
class SectionLayout {
  readonly section: ConversationSection;
  readonly style: ConversationImageStyle;
  readonly theme: ConversationImageTheme;
  readonly userBubble: boolean;
  readonly lead: boolean;
  readonly answerRule: boolean;
  readonly contentWidth: number;
  readonly bubbleWidth: number;

  constructor(section: ConversationSection, style: ConversationImageStyle) {
    this.section = section;
    this.style = style;
    this.theme = conversationImageTheme(style);
    this.userBubble = style === ConversationImageStyle.Transcript && section.user;
    this.lead = section.lead === true && style !== ConversationImageStyle.Transcript;
    this.answerRule = style === ConversationImageStyle.Poster && !section.user && section.kind !== 'title' && section.kind !== 'footer';
    this.contentWidth = CONVERSATION_EXPORT_WIDTH - 2 * this.theme.pagePadding;
    this.bubbleWidth = Math.round(this.contentWidth * BUBBLE_WIDTH_RATIO);
  }

  textSize(): number {
    if (this.lead) { return 19; }
    if (this.section.kind === 'heading') { return 21 - Math.min(4, this.section.block?.level || 1); }
    if (this.section.kind === 'attachment') { return 13; }
    return this.style === ConversationImageStyle.Transcript ? 15 : 16;
  }
  attachmentHeight(): number {
    const width = this.userBubble ? this.bubbleWidth - 2 * BUBBLE_PADDING :
      this.contentWidth - (this.answerRule ? ANSWER_INSET : 0);
    return Math.min(1800, Math.max(1, width * this.section.imageRatio!));
  }
  topSpacing(): number {
    if (this.userBubble) { return this.section.bubbleStart ? 12 : 0; }
    return this.section.kind === 'role' || this.section.kind === 'footer' ? 14 : 0;
  }
}

@Builder
function prose(layout: SectionLayout, value: string) {
  Text() {
    ForEach(markdownSpans(value), (span: MarkdownSpan) => {
      Span(span.text).fontWeight(layout.lead || span.kind === 'bold' ? FontWeight.Bold : FontWeight.Normal)
        .fontStyle(span.kind === 'italic' ? FontStyle.Italic : FontStyle.Normal)
        .fontFamily(span.kind === 'code' ? 'monospace' : 'sans-serif')
        .decoration({ type: span.kind === 'strike' ? TextDecorationType.LineThrough : TextDecorationType.None })
    }, markdownSpanKey)
  }.fontSize(layout.textSize()).lineHeight(layout.textSize() * 1.6)
    .fontWeight(layout.section.kind === 'heading' ? FontWeight.Medium : FontWeight.Normal)
    .fontColor(layout.lead ? layout.theme.accent : layout.theme.ink).width('100%').wordBreak(WordBreak.BREAK_WORD)
}

@Builder
function sectionBody(layout: SectionLayout) {
  Column() {
    if (layout.section.kind === 'data-view') {
      DataViewCard({ content: layout.section.text, snapshotMode: true })
    } else if (layout.section.kind === 'attachment-image') {
      Image('file://' + Attachments.path(layout.section.attachment!)).syncLoad(true).width('100%')
        .height(layout.attachmentHeight()).objectFit(ImageFit.Contain).interpolation(ImageInterpolation.High)
      Text(layout.section.text).fontSize(12).fontColor(layout.theme.muted).width('100%')
    } else if (layout.section.kind === 'image') {
      Image(layout.section.block!.rows[0][1]).syncLoad(true).width('100%').height(240)
        .objectFit(ImageFit.Contain).interpolation(ImageInterpolation.High)
    } else if (layout.section.kind === 'rule') {
      Divider().color(layout.theme.rule).margin({ top: 5, bottom: 5 })
    } else if (layout.section.kind === 'code') {
      Text(layout.section.text).fontFamily('monospace').fontSize(13).lineHeight(21).width('100%')
        .fontColor(layout.theme.ink).wordBreak(WordBreak.BREAK_ALL).padding(10)
        .backgroundColor(layout.theme.surface).borderRadius(8)
    } else if (layout.section.kind === 'table') {
      Row() {
        ForEach(layout.section.block!.rows[0], (cell: string) => {
          Column() { prose(layout, cell) }.layoutWeight(1).padding(4)
        }, (cell: string, index: number) => index + ':' + cell)
      }.width('100%').alignItems(VerticalAlign.Top).padding(4).border({ width: 0.5, color: layout.theme.rule })
    } else if (layout.section.kind === 'role' && !layout.section.user) {
      Text('Tinybot · AI').fontSize(12).fontWeight(FontWeight.Medium).fontColor(layout.theme.muted).width('100%')
      if (layout.section.provider || layout.section.model) {
        Row({ space: 6 }) {
          if (providerLogo(layout.section.providerPreset || '')) {
            Image(providerLogo(layout.section.providerPreset || '')).syncLoad(true).width(14).height(14)
              .fillColor(monochromeProviderLogo(layout.section.providerPreset || '') ? layout.theme.muted : undefined)
          }
          Text([layout.section.provider, layout.section.model].filter((value: string | undefined) => !!value).join(' · '))
            .fontSize(11).lineHeight(17).fontColor(layout.theme.muted)
            .layoutWeight(1).wordBreak(WordBreak.BREAK_ALL)
        }.width('100%').padding({ top: 3 })
      }
    } else if (layout.section.kind === 'title') {
      Row({ space: 5 }) {
        Image($r('app.media.tinybot')).syncLoad(true).width(20).height(20)
        Text('Tinybot').fontSize(13).fontWeight(FontWeight.Bold).fontColor(layout.theme.ink)
      }.width('100%').padding({ top: 20, bottom: 12 })
      Text() {
        if (layout.style === ConversationImageStyle.Editorial) {
          // A missing glyph in ArkUI's first family can fall back to the system before trying the next custom family.
          ForEach(layout.section.text.split(HAN_TITLE_RUN), (run: string, index: number) => {
            if (run.length > 0) {
              Span(run).fontFamily(index % 2 === 0 ? EDITORIAL_LATIN_FAMILY : EDITORIAL_HAN_FAMILY)
            }
          }, (_run: string, index: number) => String(index))
        } else {
          Span(layout.section.text)
        }
      }.fontFamily('sans-serif').fontSize(layout.theme.titleSize)
        .lineHeight(Math.ceil(layout.theme.titleSize * (layout.style === ConversationImageStyle.Editorial ? 1.38 : 1.28)))
        .fontWeight(layout.style === ConversationImageStyle.Editorial ? FontWeight.Normal : FontWeight.Bold)
        .fontColor(layout.theme.ink).width('100%').wordBreak(WordBreak.BREAK_WORD).padding({ bottom: 15 })
      Divider().color(layout.style === ConversationImageStyle.Poster ? layout.theme.accent : layout.theme.rule)
    } else if (layout.section.kind === 'role') {
      Text(layout.section.text).fontSize(12).fontWeight(FontWeight.Medium).fontColor(layout.theme.muted).width('100%')
        .padding({ top: layout.userBubble ? 7 : 0 })
    } else if (layout.section.kind === 'footer') {
      Divider().color(layout.theme.rule)
      Text(layout.section.text).fontSize(12).lineHeight(18).fontColor(layout.theme.muted).width('100%')
        .padding({ top: 10, bottom: 14 })
    } else {
      prose(layout, (layout.section.kind === 'list' ? (layout.section.block?.rows[0][0] || '•') + ' ' : '') + layout.section.text)
    }
  }.width('100%')
}

@Builder
function renderSection(layout: SectionLayout) {
  Column() {
    if (layout.userBubble) {
      Row() {
        Column() { sectionBody(layout) }.width(layout.bubbleWidth)
          .padding({ left: BUBBLE_PADDING, right: BUBBLE_PADDING, top: 3, bottom: layout.section.bubbleEnd ? 9 : 3 })
          .backgroundColor(layout.theme.surface)
          .borderRadius({ topLeft: layout.section.bubbleStart ? 18 : 0, topRight: layout.section.bubbleStart ? 18 : 0,
            bottomLeft: layout.section.bubbleEnd ? 18 : 0, bottomRight: layout.section.bubbleEnd ? 5 : 0 })
      }.width('100%').justifyContent(FlexAlign.End)
    } else {
      Column() { sectionBody(layout) }.width('100%')
        .padding({ left: layout.answerRule ? ANSWER_INSET : 0, top: 4, bottom: 4 })
        .border({ width: { left: layout.answerRule ? 2 : 0 }, color: layout.theme.accent })
    }
  }.width(CONVERSATION_EXPORT_WIDTH)
    .padding({ left: layout.theme.pagePadding, right: layout.theme.pagePadding, top: layout.topSpacing() })
    .backgroundColor(layout.theme.page)
}

@Builder
export function conversationExportSection(section: ConversationSection, style: ConversationImageStyle) {
  renderSection(new SectionLayout(section, style))
}
