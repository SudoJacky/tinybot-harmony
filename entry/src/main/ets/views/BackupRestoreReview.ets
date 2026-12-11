import { UIContext } from '@kit.ArkUI';
import { AppData } from '../model/Conversation';
import { BackupRestoreReport, backupRestoreReport } from '../model/BackupRestoreReport';
import { discardBackupImport } from '../model/BackupImport';
import { t } from '../model/I18n';
import { Cancellation } from '../services/Cancellation';

export async function confirmBackupRestore(context: UIContext, report: BackupRestoreReport, cancellation?: Cancellation): Promise<boolean> {
  let unsubscribe = (): void => {};
  try {
    return await new Promise<boolean>((resolve) => {
      if (cancellation?.cancelled) { resolve(false); return; }
      unsubscribe = cancellation?.onCancel(() => resolve(false)) ?? unsubscribe;
      context.showAlertDialog({ title: t('确认恢复内容'),
        message: report.configurationOnly ? t('从此版本导入设置和连接凭据。已有连接优先。') :
          t('新增 {0} 个会话，跳过 {1} 个已有版本，另存 {2} 个冲突副本。原有会话和文件会保留。',
          [report.added, report.skipped, report.copied]),
        primaryButton: { value: t('取消'), action: () => resolve(false) },
        secondaryButton: { value: t('恢复备份'), action: () => resolve(true) }, cancel: () => resolve(false) });
    });
  } finally { unsubscribe(); }
}

export async function reviewBackupRestore(context: UIContext, data: AppData): Promise<boolean> {
  let accepted = false;
  try {
    accepted = await confirmBackupRestore(context, backupRestoreReport(data));
    return accepted;
  } finally { if (!accepted) { await discardBackupImport(data); } }
}
