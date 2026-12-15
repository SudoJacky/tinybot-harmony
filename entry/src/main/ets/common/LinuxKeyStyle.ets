class LinuxKeyStyle implements AttributeModifier<ButtonAttribute> {
  applyNormalAttribute(button: ButtonAttribute): void {
    button.type(ButtonType.Normal).focusOnTouch(false).height(44).constraintSize({ minWidth: 44 })
      .padding({ left: 5, right: 5 }).fontFamily('monospace').fontWeight(FontWeight.Medium)
      .fontColor($r('app.color.text_primary'))
      .linearGradient({ angle: 180, colors: [[$r('app.color.console_key_top'), 0], [$r('app.color.console_key_bottom'), 1]] })
      .border({ width: { top: 0.5, left: 0.5, right: 0.5, bottom: 1 }, color: $r('app.color.console_key_edge'), radius: 9 })
      .shadow({ radius: 2, offsetY: 1, color: '#17000000' });
  }
}

export const linuxKeyStyle: LinuxKeyStyle = new LinuxKeyStyle();
