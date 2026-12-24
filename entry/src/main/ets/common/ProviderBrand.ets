// Keep brand assets in the UI layer; profiles retain only their existing preset ID.
export function providerLogo(presetId: string): Resource | undefined {
  switch (presetId) {
    case 'deepseek': return $r('app.media.logo_deepseek');
    case 'dashscope': return $r('app.media.logo_dashscope');
    case 'openai':
    case 'openai-responses': return $r('app.media.logo_openai');
    case 'zai': return $r('app.media.logo_zai');
    case 'kimi': return $r('app.media.logo_kimi');
    case 'minimax': return $r('app.media.logo_minimax');
    case 'mimo': return $r('app.media.logo_mimo');
    case 'volcengine': return $r('app.media.logo_volcengine');
    case 'ollama': return $r('app.media.logo_ollama');
    case 'anthropic': return $r('app.media.logo_anthropic');
    case 'google': return $r('app.media.logo_google');
    case 'openrouter': return $r('app.media.logo_openrouter');
    case 'siliconflow': return $r('app.media.logo_siliconflow');
    case 'vercel': return $r('app.media.logo_vercel');
    case 'opencode-go': return $r('app.media.logo_opencode_go');
    case 'command-code': return $r('app.media.logo_command_code');
    case 'opendesign': return $r('app.media.logo_opendesign');
    default: return undefined;
  }
}

export function monochromeProviderLogo(presetId: string): boolean {
  return ['openai', 'openai-responses', 'ollama', 'anthropic', 'vercel', 'opencode-go', 'opendesign'].includes(presetId);
}

interface ProviderGlyphOptions { preset: string; iconSize: number; }

@Builder
export function providerGlyph($$: ProviderGlyphOptions) {
  if (monochromeProviderLogo($$.preset)) {
    Image(providerLogo($$.preset)).width($$.iconSize).height($$.iconSize).objectFit(ImageFit.Contain)
      .fillColor($r('app.color.text_primary')).flexShrink(0).accessibilityLevel('no')
  } else if (providerLogo($$.preset)) {
    Image(providerLogo($$.preset)).width($$.iconSize).height($$.iconSize).objectFit(ImageFit.Contain)
      .flexShrink(0).accessibilityLevel('no')
  } else {
    SymbolGlyph($r('sys.symbol.cloud')).fontSize($$.iconSize).fontColor([$r('app.color.text_secondary')])
      .flexShrink(0).accessibilityLevel('no')
  }
}
