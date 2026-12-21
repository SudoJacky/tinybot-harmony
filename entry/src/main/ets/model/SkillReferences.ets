import { BUILTIN_SKILL_DOCUMENTS, BuiltinSkillDocument, USER_GUIDE_PAGES } from './BuiltinSkillCatalog';
import { SkillData } from './Skills';

// Only an unmodified bundled Skill can read that Skill's packaged references.
export function builtinSkillInfo(skill: SkillData): BuiltinSkillDocument | undefined {
  if (skill.source) { return undefined; }
  return BUILTIN_SKILL_DOCUMENTS.find((entry) => entry.name === skill.name && entry.document === skill.document &&
    entry.files.length === skill.files.length && entry.files.every((file, index) => {
      const local = skill.files[index];
      return !local.asset && file.path === local.path && file.content === local.content;
    }));
}

export function skillReferencePaths(skill: SkillData, builtin: BuiltinSkillDocument | undefined = builtinSkillInfo(skill)): string[] {
  return skill.files.map((file) => file.path).concat(builtin?.resources || [],
    builtin?.userGuide ? USER_GUIDE_PAGES.map((file) => file.path) : []);
}

export interface SkillPathPage { files: string[]; nextFileOffset?: number; }

// Keep file names from displacing the instructions in chat history or a single tool response.
export function skillPathPage(skill: SkillData, offset: number = 0): SkillPathPage {
  const paths = skillReferencePaths(skill);
  const files: string[] = [];
  let length = 0;
  for (let index = offset; index < paths.length; index++) {
    length += JSON.stringify(paths[index]).length + 1;
    if (length > 8000) { return { files: files, nextFileOffset: index }; }
    files.push(paths[index]);
  }
  return { files: files };
}
