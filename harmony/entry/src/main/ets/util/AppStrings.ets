import { common } from '@kit.AbilityKit';

export class AppStrings {
  private static context: common.Context | null = null;

  static init(context: common.Context): void {
    AppStrings.context = context;
  }

  static get(name: string): string {
    const ctx = AppStrings.context;
    if (ctx === null) {
      return name;
    }
    try {
      return ctx.resourceManager.getStringByNameSync(name);
    } catch (_err) {
      return name;
    }
  }

  static format(name: string, ...args: Array<string | number>): string {
    const template = AppStrings.get(name);
    let idx = 0;
    let out = '';
    let i = 0;
    while (i < template.length) {
      if (template.charAt(i) === '%' && i + 1 < template.length) {
        const next = template.charAt(i + 1);
        if (next === '%') {
          out += '%';
          i += 2;
          continue;
        }
        if (next === 's' || next === 'd') {
          if (idx < args.length) {
            out += String(args[idx]);
            idx++;
          }
          i += 2;
          continue;
        }
      }
      out += template.charAt(i);
      i++;
    }
    return out;
  }
}
