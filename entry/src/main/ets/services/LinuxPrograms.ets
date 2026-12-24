import { util } from '@kit.ArkTS';
import { t } from '../model/I18n';
import { LINUX_LANGUAGES, linuxFileLanguage } from '../model/LinuxLanguage';
import { SkillData, SkillFile, skillPath } from '../model/Skills';
import { SkillAssetReader } from './SkillTools';
import { ToolFailure } from '../model/ToolFailure';
import { Cancellation } from './Cancellation';
import { LinuxJob, linuxRuntime } from './LinuxRuntime';
import { linuxProjectDirectory, linuxProjectItem, linuxTransferPaths, validateLinuxArgs } from './LinuxJobConfig';
import { LinuxFileOptions } from './LinuxTransfer';
import { ToolApproval, requestScript } from './ToolApproval';
import { StreamingJobWorkspace, WorkspaceListing } from './WorkspaceFiles';
import { workspaceRelativePath } from './WorkspaceTools';

export type LinuxActionRunner = (id: string, inputs: Object, signal: Cancellation, callId: string) => Promise<string>;
export interface LinuxSkillAccess { list: () => SkillData[]; selected: string; readAsset?: SkillAssetReader; }
interface ScriptSource { file: SkillFile; archive?: string; }

export interface ProgramRequest extends LinuxFileOptions {
  projectFiles?: boolean;
  language?: string;
  source?: string;
  session?: string;
  script?: string;
  skill?: string;
  action?: string;
  args?: Object;
}

function invalid(): ToolFailure {
  return new ToolFailure('INVALID_ARGUMENTS', 'Use language + source or a .py/.sh/.js/.tsx script (up to 32768 characters). ' +
    'Only inline source without files or args can run in the live terminal.', 'fix_arguments');
}

function readSkillScript(access: LinuxSkillAccess | undefined, name: string, path: string): ScriptSource {
  const skill = access?.list().find((item: SkillData) => item.name === name && item.enabled &&
    (!item.manualOnly || access?.selected === name));
  const file = skill?.files.find((item) => item.path === path);
  if (!file || file.asset?.binary) { throw new ToolFailure('PERMISSION_DENIED', t('当前无法使用此 Skill 脚本。'), 'check_permissions'); }
  return { file: file, archive: skill?.source?.archive };
}

function checkImport(): void {
  if (!linuxRuntime.toolEnabled || !linuxRuntime.snapshot().settings.allowInput) {
    throw new ToolFailure('PERMISSION_DENIED', t('Linux 沙盒未获准从工作区导入文件。'), 'check_permissions');
  }
}

// Expand once per launch, before LAN approval. Keep the user's command and
// editor draft unexpanded so restarting also picks up new or removed files.
async function includeProject(job: LinuxJob, entry: string, directory: string, files: StreamingJobWorkspace,
  signal: Cancellation): Promise<void> {
  const inputs = new Set<string>(linuxTransferPaths(job.inputPath, job.inputPaths));
  if (inputs.has(entry)) { throw new Error(t('入口脚本无需再添加为输入文件。')); }
  const directories = [directory];
  while (directories.length) {
    const folder = directories.pop()!;
    let offset: number | undefined = 0;
    while (offset !== undefined) {
      signal.check();
      checkImport();
      const page: WorkspaceListing = await files.list(folder, signal, offset);
      for (const item of page.entries) {
        if (!linuxProjectItem(item.name) || item.kind === 'symlink') { continue; }
        const path = workspaceRelativePath(folder + '/' + item.name, false);
        if (item.kind === 'directory') { directories.push(path); }
        else if (item.kind === 'file' && path !== entry) { inputs.add(path); }
      }
      offset = page.nextOffset;
    }
  }
  signal.check();
  checkImport();
  job.entry = entry;
  job.projectFiles = true;
  job.inputPaths = inputs.size ? Array.from(inputs) : undefined;
}

export function withLinuxJob(request: ProgramRequest, files: StreamingJobWorkspace, cancellation: Cancellation,
  run: (job: LinuxJob) => Promise<string>, approval?: ToolApproval, skills?: LinuxSkillAccess,
  action?: LinuxActionRunner, callId: string = '', editorPath?: string): Promise<string> {
  if (request && request.action !== undefined) {
    if (!action || typeof request.action !== 'string' || !request.action ||
      Object.keys(request).some((key) => key !== 'action' && key !== 'args')) { throw invalid(); }
    validateLinuxArgs(request.args);
    const empty: Record<string, Object> = {};
    return action(request.action, request.args ?? empty, cancellation, callId);
  }
  if (!request || typeof request !== 'object' || Array.isArray(request) ||
    Object.keys(request).some((key: string) => !['language', 'source', 'session', 'script', 'skill', 'args',
      'inputPath', 'outputPath', 'inputPaths', 'outputPaths', 'projectFiles'].includes(key)) ||
    (request.projectFiles !== undefined && (typeof request.projectFiles !== 'boolean' || request.skill !== undefined ||
      (!request.script && !editorPath) || (request.projectFiles && request.inputPath !== undefined))) ||
    (request.session !== undefined && !['terminal', 'workspace'].includes(request.session)) ||
    (request.session === 'terminal' && (request.inputPath !== undefined || request.outputPath !== undefined ||
      request.inputPaths !== undefined || request.outputPaths !== undefined || request.args !== undefined || request.script !== undefined)) ||
    (request.inputPath !== undefined && typeof request.inputPath !== 'string') ||
    (request.outputPath !== undefined && typeof request.outputPath !== 'string')) { throw invalid(); }
  validateLinuxArgs(request.args);
  const script = request.script;
  const skill = request.skill;
  let source = request.source;
  let language = request.language;
  const prepare = (job: LinuxJob): Promise<string> => {
    const entry = editorPath || script;
    if (!entry) { return run(job); }
    if (editorPath && (job.language === 'javascript' || job.language === 'tsx' || request.projectFiles)) {
      if (linuxFileLanguage(editorPath) !== job.language) { throw new Error(t('文件扩展名应与脚本语言一致。')); }
      job.entry = workspaceRelativePath(editorPath, false);
    }
    const auto = request.projectFiles ?? (!!script && request.inputPath === undefined && request.inputPaths === undefined);
    const directory = auto ? linuxProjectDirectory(entry) : '';
    if (!directory) {
      if (request.projectFiles) { throw invalid(); }
      return run(job);
    }
    return includeProject(job, entry, directory, files, cancellation).then(() => run(job));
  };
  if (script !== undefined) {
    if (typeof script !== 'string' || source !== undefined) { throw invalid(); }
    const inferred = linuxFileLanguage(script);
    if (!inferred) { throw invalid(); }
    if (language !== undefined && language !== inferred) {
      throw new ToolFailure('INVALID_ARGUMENTS', t('脚本语言与文件扩展名不符，使用 script 时可省略 language。'), 'fix_arguments');
    }
    language = inferred;
    if (skill !== undefined) {
      if (typeof skill !== 'string' || !skill || !script.startsWith('scripts/')) { throw invalid(); }
      try { skillPath(script); } catch (_) { throw invalid(); }
      const reviewed = readSkillScript(skills, skill, script);
      const digest = reviewed.file.asset?.sha256;
      const sourceText = reviewed.file.content;
      const verify = (): void => {
        const current = readSkillScript(skills, skill, script);
        if (current.archive !== reviewed.archive || current.file.asset?.sha256 !== digest ||
          current.file.content !== sourceText) {
          throw new ToolFailure('PERMISSION_DENIED', t('Skill 脚本已更改，请重新确认。'), 'check_permissions');
        }
      };
      if (reviewed.file.asset) {
        if (!skills?.readAsset || !reviewed.archive) { throw new Error(t('本机缺少附件，请在“我的技能”中恢复。')); }
        return skills.readAsset(reviewed.archive, reviewed.file, cancellation).then((text: string) => {
          cancellation.check(); verify();
          return approveProgram(request, buildJob(request, language, text, verify), run, cancellation, approval);
        });
      }
      return approveProgram(request, buildJob(request, language, sourceText, verify), run, cancellation, approval);
    } else {
      checkImport();
      return files.readJobInput(workspaceRelativePath(script, false), 4 * 32768, cancellation).then((bytes: Uint8Array) => {
        cancellation.check();
        let text: string;
        try { text = util.TextDecoder.create('utf-8', { fatal: true }).decodeToString(bytes); }
        catch (_) { throw new ToolFailure('INVALID_ARGUMENTS', 'Script must be UTF-8 text.', 'fix_arguments'); }
        checkImport();
        return prepare(buildJob(request, language, text, checkImport));
      });
    }
  } else if (skill !== undefined) { throw invalid(); }
  const job = buildJob(request, language, source);
  if (job.session !== 'terminal') { return prepare(job); }
  return approveProgram(request, job, run, cancellation, approval);
}

function approveProgram(request: ProgramRequest, job: LinuxJob, run: (job: LinuxJob) => Promise<string>,
  cancellation: Cancellation, approval?: ToolApproval): Promise<string> {
  const skill = request.skill;
  if (!approval) { throw new ToolFailure('PERMISSION_DENIED', 'Execution approval unavailable.', 'use_workspace'); }
  const permission = requestScript(approval, skill !== undefined ? t('允许执行此 Skill 脚本？') : t('允许助手操作当前终端？'), {
    language: job.language, source: job.source,
    notice: skill !== undefined ? t('仅允许本次执行。请检查代码、参数和文件路径。') :
      t('仅允许本次执行。命令可以读取和修改当前终端的环境。'),
    parameters: skill !== undefined ? JSON.stringify(request, null, 2) : undefined
  }, cancellation);
  return permission.then(async () => {
    cancellation.check();
    await Promise.resolve(job.verify?.());
    cancellation.check();
    return run(job);
  });
}

function buildJob(request: ProgramRequest, language?: string, source?: string, verify?: () => void): LinuxJob {
  if (!language || !LINUX_LANGUAGES.includes(language) || typeof source !== 'string' || source.includes('\0') ||
    (language === 'tsx' && (request.outputPaths !== undefined || request.session === 'terminal' ||
      (request.outputPath !== undefined && !/\.html?$/i.test(request.outputPath)))) ||
    !source.trim() || source.length > 32768) { throw invalid(); }
  const job: LinuxJob = { language: language, source: source, session: request.session, args: request.args, verify: verify,
    inputPath: request.inputPath, outputPath: request.outputPath, inputPaths: request.inputPaths, outputPaths: request.outputPaths };
  if (request.script && (language === 'javascript' || language === 'tsx')) { job.entry = request.script; }
  return job;
}
