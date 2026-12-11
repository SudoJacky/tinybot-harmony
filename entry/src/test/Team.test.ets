import { describe, expect, it } from '@ohos/hypium';
import { TeamMember, TeamPlan, TeamRun, TeamTaskRecord, recoverTeams, teamPlan, validateTeamPlan } from '../main/ets/model/Team';

function fixtureMembers(): TeamMember[] {
  return [{ id: 'researcher', name: 'Researcher', instructions: 'Collect evidence.' },
    { id: 'analyst', name: 'Analyst', instructions: 'Analyze evidence.' },
    { id: 'editor', name: 'Editor', instructions: 'Integrate results.' }];
}
function fixturePlan(): TeamPlan {
  return { tasks: [
    { id: 'a', title: '研究A', memberId: 'researcher', instructions: '收集A', dependencies: [] },
    { id: 'b', title: '分析B', memberId: 'analyst', instructions: '收集B', dependencies: [] },
    { id: 'final', title: '汇总', memberId: 'editor', instructions: '汇总A和B', dependencies: ['a', 'b'] }
  ], finalTaskId: 'final' };
}
function fixtureRun(): TeamRun {
  return { id: 'run1', goal: '测试目标', members: fixtureMembers(), concurrency: 2, model: { providerId: 'test', modelId: 'model' },
    revision: 0, status: 'planned', error: '', createdAt: 1, finalTaskId: 'final', planning: { content: '', steps: [] },
    tasks: fixturePlan().tasks.map((task): TeamTaskRecord => { return { task: task, status: 'pending', attempts: [] }; }) };
}
function rejectsPlan(plan: TeamPlan, fragment: string): void {
  let error = ''; try { validateTeamPlan(plan, fixtureMembers()); } catch (caught) { error = (caught as Error).message; }
  expect(error.includes(fragment)).assertTrue();
}

export default function teamTests(): void {
  describe('Teams', () => {
    it('validates_cycle_missing_owner_and_disconnected_plan', 0, () => {
      const cycle = fixturePlan(); cycle.tasks[0].dependencies = ['final']; rejectsPlan(cycle, '循环');
      const missing = fixturePlan(); missing.tasks[1].dependencies = ['missing']; rejectsPlan(missing, '依赖');
      const owner = fixturePlan(); owner.tasks[0].memberId = 'nobody'; rejectsPlan(owner, '负责人');
      const disconnected = fixturePlan(); disconnected.tasks[2].dependencies = ['a']; rejectsPlan(disconnected, '汇入');
    });
    it('validatesStructuredChatPlansWithoutAFinalWorker', 0, () => {
      const plan = fixturePlan(); plan.finalTaskId = '';
      validateTeamPlan(plan, fixtureMembers(), true);
      let error = ''; try { validateTeamPlan(fixturePlan(), fixtureMembers(), true); } catch (caught) { error = (caught as Error).message; }
      expect(error.includes('聊天团队')).assertTrue();
    });
    it('restart_marks_running_work_interrupted_without_replaying', 0, () => {
      const run = fixtureRun(); run.status = 'running'; run.tasks[0].status = 'running';
      run.tasks[0].attempts.push({ id: 'attempt1', status: 'running', startedAt: 1, error: '', turn: { content: '部分内容', steps: [] } });
      recoverTeams([run]); expect(run.status).assertEqual('interrupted'); expect(run.tasks[0].status).assertEqual('interrupted');
      expect(run.tasks[0].attempts[0].turn.content).assertEqual('部分内容'); expect(run.tasks[1].status).assertEqual('pending');
      validateTeamPlan(teamPlan(run), run.members);
    });
  });
}
