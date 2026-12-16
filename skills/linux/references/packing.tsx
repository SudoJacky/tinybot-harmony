// Use Vue's browser build to compile the template without a server.
import { createApp } from 'vue/dist/vue.esm-browser.prod.js'

const style = document.createElement('style')
style.textContent = `
  body { background: #f1f5fb; color: #162e4c; font: 16px system-ui; accent-color: #2862ba }
  main { max-width: 420px; margin: auto; padding: 22px }
  header, label, form { display: flex; align-items: center; gap: 12px }
  h1 { font-size: 23px; margin: 0 auto 0 0 }
  progress { width: 100%; margin: 12px 0 20px }
  section { border-radius: 18px; padding: 0 16px; background: white }
  label { min-height: 58px; overflow-wrap: anywhere; cursor: pointer }
  label + label { border-top: 1px solid #e6ecf3 }
  input[type=checkbox] { margin: 0; width: 22px; height: 22px; flex-shrink: 0 }
  input:checked + span { color: #607185; text-decoration: line-through }
  form { margin-top: 16px }
  form input, button { border: 0; border-radius: 14px; font: inherit; padding: 13px }
  form input { min-width: 0; flex: 1 }
  button { background: #245dae; color: white }
  button:disabled { opacity: .55 }
`
document.head.append(style)

createApp({
  data: () => ({
    items: ['身份证', '充电器', '耳机', '雨伞'],
    packed: ['身份证'],
    next: ''
  }),
  methods: {
    add() {
      const item = this.next.trim()
      if (item && !this.items.includes(item)) this.items.push(item)
      this.next = ''
    }
  },
  template: `
    <main>
      <header><h1>行李清单</h1><b aria-live="polite">{{ packed.length }} / {{ items.length }}</b></header>
      <progress aria-label="已装好" :value="packed.length" :max="items.length"></progress>
      <section>
        <label v-for="item in items" :key="item">
          <input type="checkbox" v-model="packed" :value="item">
          <span>{{ item }}</span>
        </label>
      </section>
      <form @submit.prevent="add">
        <input v-model.trim="next" placeholder="还要带什么？" aria-label="新物品" maxlength="32">
        <button :disabled="!next || items.includes(next)">添加</button>
      </form>
    </main>
  `
}).mount('#root')
