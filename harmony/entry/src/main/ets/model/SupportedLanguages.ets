import { UserSettingsDefaults } from './UserSettings';

export class LanguageOption {
  readonly code: string;
  readonly labelKey: string;

  constructor(code: string, labelKey: string) {
    this.code = code;
    this.labelKey = labelKey;
  }
}

export class SupportedLanguages {
  private static readonly OFFICIAL: Array<LanguageOption> = [
    new LanguageOption('af', 'lang_af'),
    new LanguageOption('ak', 'lang_ak'),
    new LanguageOption('sq', 'lang_sq'),
    new LanguageOption('am', 'lang_am'),
    new LanguageOption('ar', 'lang_ar'),
    new LanguageOption('hy', 'lang_hy'),
    new LanguageOption('az', 'lang_az'),
    new LanguageOption('eu', 'lang_eu'),
    new LanguageOption('be', 'lang_be'),
    new LanguageOption('bn', 'lang_bn'),
    new LanguageOption('bg', 'lang_bg'),
    new LanguageOption('my', 'lang_my'),
    new LanguageOption('ca', 'lang_ca'),
    new LanguageOption('zh-Hans', 'lang_zh_hans'),
    new LanguageOption('zh-Hant', 'lang_zh_hant'),
    new LanguageOption('hr', 'lang_hr'),
    new LanguageOption('cs', 'lang_cs'),
    new LanguageOption('da', 'lang_da'),
    new LanguageOption('nl', 'lang_nl'),
    new LanguageOption('en', 'lang_en'),
    new LanguageOption('et', 'lang_et'),
    new LanguageOption('fil', 'lang_fil'),
    new LanguageOption('fi', 'lang_fi'),
    new LanguageOption('fr', 'lang_fr'),
    new LanguageOption('gl', 'lang_gl'),
    new LanguageOption('ka', 'lang_ka'),
    new LanguageOption('de', 'lang_de'),
    new LanguageOption('el', 'lang_el'),
    new LanguageOption('gu', 'lang_gu'),
    new LanguageOption('ha', 'lang_ha'),
    new LanguageOption('he', 'lang_he'),
    new LanguageOption('hi', 'lang_hi'),
    new LanguageOption('hu', 'lang_hu'),
    new LanguageOption('is', 'lang_is'),
    new LanguageOption('id', 'lang_id'),
    new LanguageOption('it', 'lang_it'),
    new LanguageOption('ja', 'lang_ja'),
    new LanguageOption('jv', 'lang_jv'),
    new LanguageOption('kn', 'lang_kn'),
    new LanguageOption('kk', 'lang_kk'),
    new LanguageOption('km', 'lang_km'),
    new LanguageOption('rw', 'lang_rw'),
    new LanguageOption('ko', 'lang_ko'),
    new LanguageOption('lo', 'lang_lo'),
    new LanguageOption('lv', 'lang_lv'),
    new LanguageOption('lt', 'lang_lt'),
    new LanguageOption('mk', 'lang_mk'),
    new LanguageOption('ms', 'lang_ms'),
    new LanguageOption('ml', 'lang_ml'),
    new LanguageOption('mr', 'lang_mr'),
    new LanguageOption('mn', 'lang_mn'),
    new LanguageOption('ne', 'lang_ne'),
    new LanguageOption('no', 'lang_no'),
    new LanguageOption('fa', 'lang_fa'),
    new LanguageOption('pl', 'lang_pl'),
    new LanguageOption('pt-BR', 'lang_pt_br'),
    new LanguageOption('pt-PT', 'lang_pt_pt'),
    new LanguageOption('pa', 'lang_pa'),
    new LanguageOption('ro', 'lang_ro'),
    new LanguageOption('ru', 'lang_ru'),
    new LanguageOption('sr', 'lang_sr'),
    new LanguageOption('sd', 'lang_sd'),
    new LanguageOption('si', 'lang_si'),
    new LanguageOption('sk', 'lang_sk'),
    new LanguageOption('sl', 'lang_sl'),
    new LanguageOption('es', 'lang_es'),
    new LanguageOption('su', 'lang_su'),
    new LanguageOption('sw', 'lang_sw'),
    new LanguageOption('sv', 'lang_sv'),
    new LanguageOption('ta', 'lang_ta'),
    new LanguageOption('te', 'lang_te'),
    new LanguageOption('th', 'lang_th'),
    new LanguageOption('tr', 'lang_tr'),
    new LanguageOption('uk', 'lang_uk'),
    new LanguageOption('ur', 'lang_ur'),
    new LanguageOption('uz', 'lang_uz'),
    new LanguageOption('vi', 'lang_vi'),
    new LanguageOption('zu', 'lang_zu')
  ];

  private static readonly FEATURED_CODES: Array<string> = [
    'zh-Hans', 'zh-Hant', 'en', 'ja', 'ko',
    'es', 'fr', 'de', 'ru', 'pt-BR', 'pt-PT',
    'it', 'ar', 'hi', 'th', 'vi', 'id', 'tr', 'pl', 'nl', 'uk'
  ];

  private static byCodeCache: Map<string, LanguageOption> | null = null;
  private static targetOptionsCache: Array<LanguageOption> | null = null;

  private static getByCodeMap(): Map<string, LanguageOption> {
    if (SupportedLanguages.byCodeCache !== null) {
      return SupportedLanguages.byCodeCache;
    }
    const map = new Map<string, LanguageOption>();
    for (let i = 0; i < SupportedLanguages.OFFICIAL.length; i++) {
      const opt = SupportedLanguages.OFFICIAL[i];
      map.set(opt.code.toLowerCase(), opt);
    }
    SupportedLanguages.byCodeCache = map;
    return map;
  }

  static getTargetOptions(): Array<LanguageOption> {
    if (SupportedLanguages.targetOptionsCache !== null) {
      return SupportedLanguages.targetOptionsCache;
    }
    const byCode = SupportedLanguages.getByCodeMap();
    const featuredSet = new Set<string>();
    const result: Array<LanguageOption> = [];
    for (let i = 0; i < SupportedLanguages.FEATURED_CODES.length; i++) {
      const key = SupportedLanguages.FEATURED_CODES[i].toLowerCase();
      featuredSet.add(key);
      const found = byCode.get(key);
      if (found !== undefined) {
        result.push(found);
      }
    }
    for (let i = 0; i < SupportedLanguages.OFFICIAL.length; i++) {
      const opt = SupportedLanguages.OFFICIAL[i];
      if (!featuredSet.has(opt.code.toLowerCase())) {
        result.push(opt);
      }
    }
    SupportedLanguages.targetOptionsCache = result;
    return result;
  }

  static labelKeyOf(code: string): string {
    const opt = SupportedLanguages.getByCodeMap().get(code.toLowerCase());
    return opt !== undefined ? opt.labelKey : 'lang_zh_hans';
  }

  static canonicalOrDefault(code: string): string {
    const trimmed = code.trim();
    if (trimmed.length === 0) {
      return UserSettingsDefaults.TARGET_LANGUAGE;
    }
    const lower = trimmed.toLowerCase();
    if (lower === 'nb' || lower === 'nn') {
      return 'no';
    }
    const opt = SupportedLanguages.getByCodeMap().get(lower);
    return opt !== undefined ? opt.code : UserSettingsDefaults.TARGET_LANGUAGE;
  }
}
