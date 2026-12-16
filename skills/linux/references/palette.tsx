// Browser entry • try editing the initial hue.
const root = document.getElementById('root')!
root.innerHTML = `
<style>
* { box-sizing: border-box }
body { font: 15px system-ui; color: #202828; background: #f5f6f3 }
main { max-width: 660px; padding: 24px 18px; margin: auto }
h1 { font-size: 23px; margin: 0 0 20px }
section { display: flex; height: clamp(145px, 36vh, 320px); border-radius: 18px; overflow: hidden }
button { flex: 1; border: 0; padding: 0 0 14px; cursor: pointer;
  display: flex; align-items: end; justify-content: center }
button:focus-visible { outline: 3px solid #172023; outline-offset: -4px }
span { font: 13px monospace; color: #172023; background: #fff; border-radius: 8px; padding: 6px }
button[aria-pressed=true] span { color: #fff; background: #172023; box-shadow: 0 0 0 2px white }
label { display: flex; justify-content: space-between; margin: 22px 0 8px }
input { width: 100%; height: 32px; margin: 0 }
code { display: block; padding: 14px; background: white; border-radius: 12px; margin-top: 14px; user-select: all }
</style>
<main>
  <h1>配色实验室</h1>
  <section aria-label="选择亮度"></section>
  <label for="hue">色相 <b></b></label>
  <input id="hue" type="range" min="0" max="360" value="168">
  <code aria-live="polite"></code>
</main>`

const hue = root.querySelector('input')!
const levels = [88, 72, 54, 36, 20]
let selected = 54
const swatches = levels.map(light => {
  const button = document.createElement('button')
  button.innerHTML = '<span>' + light + '%</span>'
  button.onclick = () => { selected = light; update() }
  root.querySelector('section')!.append(button)
  return button
})
function update() {
  const degrees = hue.valueAsNumber
  const color = (n: number) => 'hsl(' + degrees + ', 58%, ' + n + '%)'
  swatches.forEach((button, i) => {
    button.style.background = color(levels[i])
    button.setAttribute('aria-pressed', String(levels[i] === selected))
  })
  root.querySelector('b')!.textContent = degrees + '°'
  root.querySelector('code')!.textContent = '--accent: ' + color(selected) + ';'
  hue.style.accentColor = color(36)
}
hue.oninput = update
update()
