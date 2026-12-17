// 工作区预览禁止动态生成代码，用 h 直接渲染，导出的 HTML 也能离线打开。
import { createApp, h, ref } from 'vue'

const style = document.createElement('style')
style.textContent = `
  body { background: #f1f5fb; color: #162e4c; font: 16px system-ui; accent-color: #2862ba }
  main { max-width: 420px; margin: auto; padding: 22px }
  header, label, footer { display: flex; align-items: center; gap: 12px }
  h1 { font-size: 23px; margin: 0 auto 0 0 }
  progress { width: 100%; margin: 12px 0 20px }
  section { border-radius: 18px; padding: 0 16px; background: white }
  label { min-height: 58px; overflow-wrap: anywhere; cursor: pointer }
  label + label { border-top: 1px solid #e6ecf3 }
  input[type=checkbox] { margin: 0; width: 22px; height: 22px; flex-shrink: 0 }
  input:checked + span { color: #607185; text-decoration: line-through }
  footer { margin-top: 16px }
  footer input, button { border: 0; border-radius: 14px; font: inherit; padding: 13px }
  footer input { min-width: 0; flex: 1 }
  button { background: #245dae; color: white }
  button:disabled { opacity: .55 }
`
document.head.append(style)

const items = ref(['身份证', '充电器', '耳机', '雨伞'].map((name, i) => ({ name, packed: i === 0 })))
const next = ref('')

function canAdd() {
  const name = next.value.trim()
  return !!name && !items.value.some(item => item.name === name)
}

function add() {
  if (!canAdd()) return
  items.value.push({ name: next.value.trim(), packed: false })
  next.value = ''
}

createApp({
  render() {
    const count = items.value.filter(item => item.packed).length
    const total = items.value.length
    return h('main', [
      h('header', [h('h1', '行李清单'), h('b', { 'aria-live': 'polite' }, count + ' / ' + total)]),
      h('progress', { 'aria-label': '已装好', value: count, max: total }),
      h('section', items.value.map(item => h('label', { key: item.name }, [
        h('input', {
          type: 'checkbox', checked: item.packed,
          onChange: event => { item.packed = event.target.checked }
        }),
        h('span', item.name)
      ]))),
      h('footer', [
        h('input', {
          placeholder: '还要带什么？', 'aria-label': '新物品', maxlength: 32, value: next.value,
          onInput: event => { next.value = event.target.value },
          onKeydown: event => { if (event.key === 'Enter' && !event.isComposing) add() }
        }),
        h('button', { type: 'button', disabled: !canAdd(), onClick: add }, '添加')
      ])
    ])
  }
}).mount('#root')
