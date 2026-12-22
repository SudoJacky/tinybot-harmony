import { BUILTIN_SKILL_DOCUMENTS } from './BuiltinSkillCatalog';
import { ExtensionSettings, SkillData, SkillFile, parseSkill, validateExtensions } from './Skills';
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

// Upgrade unchanged bundles only, including the wallet template shipped through 1.4.0.
function isLegacyBundle(skill: SkillData): boolean {
  if (skill.source || !['widget', 'canvas', 'linux'].includes(skill.name)) { return false; }
  const fingerprint = versionOf(skill.document + skill.files.map((file) => file.path + file.content).join(''));
  if (skill.name === 'linux') {
    return ['5636:2618695986', '6940:1252206748', '20994:1138338823'].includes(fingerprint);
  }
  if (skill.name === 'widget') { return ['64267:2911656381', '64523:640793172'].includes(fingerprint); }
  return fingerprint === '4446:2457096279';
}

// Called on the detached startup snapshot. Persist the installation record with the documents.
// Editing, disabling, renaming or deleting a seeded Skill must survive subsequent starts.
export function seedBuiltinSkills(settings: ExtensionSettings): boolean {
  validateExtensions(settings);
  const seeded = (settings.seededBuiltinSkills || []).slice();
  const remaining = settings.skills.filter((skill) => !isRetiredBuiltinSkill(skill, seeded));
  let changed = remaining.length !== settings.skills.length;
  if (changed) { settings.skills = remaining; }
  for (const entry of BUILTIN_SKILL_DOCUMENTS) {
    const existing = settings.skills.find((skill) => skill.name === entry.name);
    const installed = seeded.includes(entry.name);
    if (installed && (!existing || !isLegacyBundle(existing))) { continue; }
    if (!installed && existing) {
      seeded.push(entry.name); changed = true; continue;
    }
    const skill = parseSkill(entry.document);
    skill.files = entry.files.map((file): SkillFile => ({ path: file.path, content: file.content }));
    if (existing) {
      skill.enabled = existing.enabled;
      settings.skills[settings.skills.indexOf(existing)] = skill;
    } else { settings.skills.push(skill); seeded.push(entry.name); }
    changed = true;
  }
  if (changed) { settings.seededBuiltinSkills = seeded; }
  validateExtensions(settings);
  return changed;
}
