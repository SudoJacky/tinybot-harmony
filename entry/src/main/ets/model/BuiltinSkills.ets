import { BUILTIN_SKILL_DOCUMENTS } from './BuiltinSkillCatalog';
import { ExtensionSettings, MAX_SKILL_TOTAL, SkillData, SkillFile, parseSkill, validateExtensions } from './Skills';
export { builtinSkillInfo } from './SkillReferences';

// Length and FNV-1a over UTF-16 code units for the shipped LF-normalized documents.
const RETIRED_BUILTIN_VERSIONS: Map<string, string[]> = new Map<string, string[]>([
  ['document-brief', ['707:3373612214', '642:1415657932', '615:2832046145', '607:4005130047']],
  ['web-research', ['587:242030950']],
  ['notes-to-actions', ['614:1097566947']],
  ['data-analysis', ['1265:1195935071', '1261:2884379493', '831:3595493593', '781:461599382']]
]);

export function isRetiredBuiltinSkill(skill: SkillData, seeded: string[]): boolean {
  const versions = RETIRED_BUILTIN_VERSIONS.get(skill.name);
  if (!versions || !seeded.includes(skill.name) || skill.source || skill.files.length > 0) { return false; }
  return versions.includes(versionOf(skill.document));
}

function versionOf(text: string): string {
  let hash = 2166136261;
  for (let index = 0; index < text.length; index++) {
    hash = Math.imul(hash ^ text.charCodeAt(index), 16777619);
  }
  return text.length + ':' + (hash >>> 0);
}

// Only the unchanged bundles shipped before query_life_panel and query_life_board can be migrated.
function usesLegacyPanelQueries(skill: SkillData): boolean {
  if (skill.source || (skill.name !== 'widget' && skill.name !== 'canvas')) { return false; }
  const version = skill.name === 'widget' ? '64267:2911656381' : '4446:2457096279';
  return versionOf(skill.document + skill.files.map((file) => file.path + file.content).join('')) === version;
}

function skillSize(document: string, files: SkillFile[]): number {
  return document.length + files.reduce((sum, file) => sum + file.content.length, 0);
}

// Called on the detached startup snapshot. Persist the installation record with the documents.
// Editing, disabling, renaming or deleting a seeded Skill must survive subsequent starts.
export function seedBuiltinSkills(settings: ExtensionSettings): boolean {
  validateExtensions(settings);
  const seeded = (settings.seededBuiltinSkills || []).slice();
  const remaining = settings.skills.filter((skill) => !isRetiredBuiltinSkill(skill, seeded));
  let changed = remaining.length !== settings.skills.length;
  if (changed) { settings.skills = remaining; }
  let total = settings.skills.reduce((sum, skill) => sum + skillSize(skill.document, skill.files), 0);
  for (const entry of BUILTIN_SKILL_DOCUMENTS) {
    const existing = settings.skills.find((skill) => skill.name === entry.name);
    const installed = seeded.includes(entry.name);
    if (installed && (!existing || !usesLegacyPanelQueries(existing))) { continue; }
    if (!installed && existing) {
      seeded.push(entry.name); changed = true; continue;
    }
    const delta = skillSize(entry.document, entry.files) - (existing ? skillSize(existing.document, existing.files) : 0);
    // Retry pending installations and upgrades when the user frees capacity.
    if (total + delta > MAX_SKILL_TOTAL) { continue; }
    const skill = existing || parseSkill(entry.document);
    skill.document = entry.document;
    skill.files = entry.files.map((file): SkillFile => ({ path: file.path, content: file.content }));
    if (!existing) { settings.skills.push(skill); seeded.push(entry.name); }
    total += delta; changed = true;
  }
  if (changed) { settings.seededBuiltinSkills = seeded; }
  validateExtensions(settings);
  return changed;
}
