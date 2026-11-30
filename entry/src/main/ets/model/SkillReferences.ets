import { BUILTIN_SKILL_DOCUMENTS, BuiltinSkillDocument, USER_GUIDE_PAGES } from './BuiltinSkillCatalog';
import { SkillData } from './Skills';

// Only an unmodified bundled Skill can read that Skill's packaged references.
export function builtinSkillInfo(skill: SkillData): BuiltinSkillDocument | undefined {
  return BUILTIN_SKILL_DOCUMENTS.find((entry) => entry.name === skill.name && entry.document === skill.document &&
    JSON.stringify(entry.files) === JSON.stringify(skill.files) && !skill.source);
}

export function skillReferencePaths(skill: SkillData, builtin: BuiltinSkillDocument | undefined = builtinSkillInfo(skill)): string[] {
  return skill.files.map((file) => file.path).concat(builtin?.resources || [],
    builtin?.userGuide ? USER_GUIDE_PAGES.map((file) => file.path) : []);
}
