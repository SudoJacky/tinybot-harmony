import { useEffect, useState } from 'react'
import { createRoot } from 'react-dom/client'
import './style.css'

type Poll = { choices: string[], votes: number[] }

function LunchPoll() {
  const [poll, setPoll] = useState<Poll>({ choices: [], votes: [] })
  const [pending, setPending] = useState(true)
  const [error, setError] = useState('')
  const total = poll.votes.reduce((sum, count) => sum + count, 0)

  async function update(index?: number) {
    setPending(true)
    setError('')
    try {
      const response = index === undefined
        ? await fetch('/api/poll')
        : await fetch('/api/vote/' + index, { method: 'POST', headers: { 'X-Poll': 'vote' } })
      if (!response.ok) throw new Error('HTTP ' + response.status)
      setPoll(await response.json())
    } catch (err) {
      const reason = err instanceof Error ? err.message : String(err)
      setError('更新失败（' + reason + '），请刷新重试。')
    } finally {
      setPending(false)
    }
  }

  useEffect(() => { update() }, [])
  return <main>
    <header>
      <span aria-live="polite">午餐投票 · {total} 票</span>
      <button disabled={pending} onClick={() => update()}>刷新</button>
    </header>
    <h1>中午吃什么？</h1>
    {error && <p role="alert">{error}</p>}
    {poll.choices.map((item, index) =>
      <button className="choice" key={item} disabled={pending} onClick={() => update(index)}>
        <i style={{ width: 100 * poll.votes[index] / (total || 1) + '%' }} />
        <strong>{item}</strong>
        <span>{poll.votes[index]} 票</span>
      </button>
    )}
  </main>
}

createRoot(document.getElementById('root')!).render(<LunchPoll />)
