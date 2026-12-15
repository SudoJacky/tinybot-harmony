import { util } from '@kit.ArkTS';
import { t } from '../model/I18n';
import { SkillData, skillPath } from '../model/Skills';
import { ToolFailure, parseToolArguments } from '../model/ToolFailure';
import { Cancellation } from './Cancellation';
import { LinuxJob, linuxRuntime } from './LinuxRuntime';
import { LinuxFileOptions } from './LinuxTransfer';
import { ToolApproval } from './ToolApproval';
import { FileJobWorkspace } from './WorkspaceFiles';
import { workspaceRelativePath } from './WorkspaceTools';

export type LinuxActionRunner = (id: string, inputs: Object, signal: Cancellation, callId: string) => Promise<string>;
export interface LinuxSkillAccess { list: () => SkillData[]; selected: string; }

interface ProgramRequest extends LinuxFileOptions {
  language?: string;
  source?: string;
  session?: string;
  script?: string;
  skill?: string;
  action?: string;
  args?: Object;
}

function invalid(): ToolFailure {
  return new ToolFailure('INVALID_ARGUMENTS', 'Use language + source or a .py/.sh script (up to 32768 characters). ' +
    'Only inline source without files or args can run in the live terminal.', 'fix_arguments');
}

export function validateLinuxArgs(args?: Object): void {
  if (args === undefined) { return; }
  if (!args || typeof args !== 'object' || Array.isArray(args) ||
    new util.TextEncoder().encodeInto(JSON.stringify(args)).length > 16384) {
    throw new ToolFailure('INVALID_ARGUMENTS', 'args must be a JSON object of up to 16 KiB.', 'fix_arguments');
  }
}

function readSkillScript(access: LinuxSkillAccess | undefined, name: string, path: string): string {
  const skill = access?.list().find((item: SkillData) => item.name === name && item.enabled &&
    (!item.manualOnly || access?.selected === name));
  const file = skill?.files.find((item) => item.path === path);
  if (!file) { throw new ToolFailure('PERMISSION_DENIED', t('当前无法使用此 Skill 脚本。'), 'check_permissions'); }
  return file.content;
}

function checkImport(): void {
  if (!linuxRuntime.toolEnabled || !linuxRuntime.snapshot().settings.allowInput) {
    throw new ToolFailure('PERMISSION_DENIED', t('Linux 沙盒未获准从工作区导入文件。'), 'check_permissions');
  }
}

export function withLinuxJob(text: string, files: FileJobWorkspace, cancellation: Cancellation,
  run: (job: LinuxJob) => Promise<string>, approval?: ToolApproval, skills?: LinuxSkillAccess,
  action?: LinuxActionRunner, callId: string = ''): Promise<string> {
  const request = parseToolArguments(text) as ProgramRequest;
  if (request && request.action !== undefined) {
    if (!action || typeof request.action !== 'string' || !request.action ||
      Object.keys(request).some((key) => key !== 'action' && key !== 'args')) { throw invalid(); }
    validateLinuxArgs(request.args);
    const empty: Record<string, Object> = {};
    return action(request.action, request.args ?? empty, cancellation, callId);
  }
  if (!request || typeof request !== 'object' || Array.isArray(request) ||
    Object.keys(request).some((key: string) => !['language', 'source', 'session', 'script', 'skill', 'args',
      'inputPath', 'outputPath', 'inputPaths', 'outputPaths'].includes(key)) ||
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
  let verify: (() => void) | undefined;
  if (script !== undefined) {
    if (typeof script !== 'string' || !/\.(py|sh)$/i.test(script) || source !== undefined || language !== undefined) { throw invalid(); }
    language = /\.py$/i.test(script) ? 'python' : 'shell';
    if (skill !== undefined) {
      if (typeof skill !== 'string' || !skill || !script.startsWith('scripts/')) { throw invalid(); }
      try { skillPath(script); } catch (_) { throw invalid(); }
      const reviewed = readSkillScript(skills, skill, script);
      source = reviewed;
      verify = (): void => {
        if (readSkillScript(skills, skill, script) !== reviewed) {
          throw new ToolFailure('PERMISSION_DENIED', t('Skill 脚本已更改，请重新确认。'), 'check_permissions');
        }
      };
    } else {
      checkImport();
      return files.readJobInput(workspaceRelativePath(script, false), 4 * 32768, cancellation).then((bytes: Uint8Array) => {
        cancellation.check();
        let text: string;
        try { text = util.TextDecoder.create('utf-8', { fatal: true }).decodeToString(bytes); }
        catch (_) { throw new ToolFailure('INVALID_ARGUMENTS', 'Script must be UTF-8 text.', 'fix_arguments'); }
        checkImport();
        return run(buildJob(request, language, text, checkImport));
      });
    }
  } else if (skill !== undefined) { throw invalid(); }
  const job = buildJob(request, language, source, verify);
  if (skill === undefined && job.session !== 'terminal') { return run(job); }
  if (!approval) { throw new ToolFailure('PERMISSION_DENIED', 'Execution approval unavailable.', 'use_workspace'); }
  const permission = skill !== undefined ? approval.request(t('允许执行此 Skill 脚本？'),
    t('仅允许本次执行。请检查代码、参数和文件路径。') + '\n\n' + JSON.stringify(request, null, 2) + '\n\n' + job.source, cancellation) :
    approval.request(t('允许助手操作当前终端？'),
      t('仅允许本次执行。命令可以读取和修改当前终端的环境。') + '\n\n' + job.language + '\n' + job.source, cancellation);
  return permission.then(() => {
    cancellation.check();
    verify?.();
    return run(job);
  });
}

function buildJob(request: ProgramRequest, language?: string, source?: string, verify?: () => void): LinuxJob {
  if ((language !== 'python' && language !== 'shell') || typeof source !== 'string' || source.includes('\0') ||
    !source.trim() || source.length > 32768) { throw invalid(); }
  const job: LinuxJob = { language: language, source: source, session: request.session, args: request.args, verify: verify,
    inputPath: request.inputPath, outputPath: request.outputPath, inputPaths: request.inputPaths, outputPaths: request.outputPaths };
  return job;
}
