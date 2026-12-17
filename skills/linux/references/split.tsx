// React is included with the standard TSX editor.
import { useState } from 'react'
import { createRoot } from 'react-dom/client'

function Split() {
  const [total, setTotal] = useState('268.80')
  const [people, setPeople] = useState(4)
  const share = Math.max(0, Number(total)) / people
  return <main>
    <style>{`
      * { box-sizing: border-box }
      body { font: 16px system-ui; background: #fff9f1; color: #332a23 }
      main { max-width: 420px; padding: 24px; margin: auto }
      h1 { font-size: 21px; margin: 0 0 20px }
      label { display: block; font-size: 14px }
      section, input { width: 100%; padding: 14px; border: 1px solid #e9dfd4;
        background: #fff; border-radius: 16px; margin: 8px 0 20px; font-size: 21px }
      section { display: flex; align-items: center; justify-content: space-between }
      button { width: 44px; height: 44px; border: none; background: #f9e8da;
        color: #6b341c; font-size: 24px; border-radius: 50% }
      button:disabled { opacity: .45 }
      footer { background: #183d35; border-radius: 16px; padding: 20px; color: #fff }
      strong { display: block; margin-top: 8px; font-size: 32px; overflow-wrap: anywhere }
    `}</style>
    <h1>一起分账</h1>
    <label>总金额
      <input type="number" min="0" step=".01" inputMode="decimal" value={total}
        onChange={e => setTotal(e.target.value)} />
    </label>
    <section>
      <button aria-label="减少人数" disabled={people === 1} onClick={() => setPeople(people - 1)}>−</button>
      {people} 人
      <button aria-label="增加人数" onClick={() => setPeople(people + 1)}>+</button>
    </section>
    <footer>每人约 <strong>¥ {share.toFixed(2)}</strong></footer>
  </main>
}

createRoot(document.getElementById('root')).render(<Split />)
