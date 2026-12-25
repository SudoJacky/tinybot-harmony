import { iconBadge } from '../common/Widgets';
import { AppearanceStyle } from '../common/AppearanceStyle';
import { SkillData } from '../model/Skills';
import { builtinSkillInfo } from '../model/SkillReferences';

export function skillArtwork(skill: SkillData): string {
  return skill.source?.category || builtinSkillInfo(skill)?.name || (skill.source ? 'imported' : 'custom:' + skill.name);
}

// The same artwork follows a skill from the catalog into the library and the composer.
function skillSymbol(category: string): Resource {
  switch (category) {
    case 'all': return $r('sys.symbol.grid');
    case 'pay-skill': return $r('sys.symbol.lock');
    case 'office': case 'office-efficiency': return $r('sys.symbol.doc_text');
    case 'content-creation': return $r('sys.symbol.pencil_tip');
    case 'modern-web-guidance': return $r('sys.symbol.worldclock');
    case 'linux': case 'dev-programming': return $r('sys.symbol.code_square');
    case 'lieflat-charts': case 'data-analysis': return $r('sys.symbol.gauge_with_dots_needle_33percent');
    case 'education': return $r('sys.symbol.lightbulb');
    case 'image-generation': return $r('sys.symbol.picture');
    case 'widget-design': case 'design-media': return $r('sys.symbol.paintpalette');
    case 'tinybot-help': return $r('sys.symbol.questionmark_circle');
    case 'knowledge-management': return $r('sys.symbol.bookmark_notepad');
    case 'widget': return $r('sys.symbol.square_grid_2x2');
    case 'canvas': return $r('sys.symbol.grid');
    case 'preview': return $r('sys.symbol.display');
    case 'sketch-to-prototype': return $r('sys.symbol.viewfinder_square');
    case 'orchestration': return $r('sys.symbol.connection');
    case 'it-ops-security': return $r('sys.symbol.checkmark_shield');
    case 'life-service': return $r('sys.symbol.person_2');
    case 'business-ops': return $r('sys.symbol.rectangle_stack');
    case 'professional': return $r('sys.symbol.folder');
    case 'imported': return $r('sys.symbol.square_and_arrow_down');
    default: return $r('sys.symbol.wand_and_stars');
  }
}

function skillTone(category: string): string {
  if (category.startsWith('custom:')) {
    const name = category.slice(7);
    return ['blue', 'amber', 'purple', 'accent'][(name.charCodeAt(0) + name.length) % 4];
  }
  switch (category) {
    case 'office': case 'office-efficiency': case 'dev-programming': case 'modern-web-guidance':
    case 'linux': case 'professional': case 'preview': return 'blue';
    case 'image-generation': case 'sketch-to-prototype': case 'widget-design':
    case 'design-media': case 'content-creation': case 'ai-agent': return 'purple';
    case 'tinybot-help': case 'education': case 'life-service': case 'pay-skill': case 'orchestration': return 'amber';
    default: return 'accent';
  }
}

function skillTint(options: SkillIconOptions): ResourceColor {
  const tone = skillTone(options.category);
  return tone === 'blue' ? $r('app.color.model_text_ink') : tone === 'purple' ? $r('app.color.model_image_ink') :
    tone === 'amber' ? $r('app.color.warning') : options.appearance.accent;
}

function skillFill(options: SkillIconOptions): ResourceColor {
  const tone = skillTone(options.category);
  return tone === 'blue' ? $r('app.color.model_text_fill') : tone === 'purple' ? $r('app.color.model_image_fill') :
    tone === 'amber' ? $r('app.color.warning_container') : options.appearance.accentContainer;
}

interface SkillIconOptions { appearance: AppearanceStyle; category: string; diameter: number; plain?: boolean; }

@Builder
export function skillIcon($$: SkillIconOptions) {
  if ($$.category.startsWith('custom:')) {
    Text($$.category.charAt(7).toUpperCase()).fontFamily($$.appearance.fontFamily)
      .fontSize(Math.round($$.diameter * 0.5)).fontWeight(FontWeight.Bold).fontColor($$.plain ? $r('app.color.text_primary') : skillTint($$))
      .width($$.diameter).height($$.diameter).textAlign(TextAlign.Center).borderRadius(Math.round($$.diameter * 0.3))
      .backgroundColor($$.plain ? $r('app.color.surface_variant') : skillFill($$)).accessibilityLevel('no')
  } else {
    iconBadge({ appearance: $$.appearance, icon: skillSymbol($$.category), diameter: $$.diameter,
      tint: $$.plain ? $r('app.color.text_primary') : skillTint($$), fill: $$.plain ? $r('app.color.surface_variant') : skillFill($$) })
  }
}
