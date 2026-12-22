import { invitationCopy } from "./invitation-copy";
import { mfaCopy } from "./mfa-copy";
import { workspaceCopy } from "./workspace-copy";
import { accountSecurityCopy } from "./account-security-copy";
import { passwordCopy } from "./password-copy";
import { documentDeliveryCopy } from "./document-delivery-copy";
import { staffCopy } from "./staff-copy";
import { approvalCopy } from "./approval-copy";
import { reviewDetailCopy } from "./review-detail-copy";
import { reviewCopy } from "./review-copy";
import { importCopy } from "./import-copy";
import { reportCopy } from "./report-copy";
import { accessSettingsCopy } from "./access-settings-copy";
import i18n from "i18next";
import { initReactI18next } from "react-i18next";
import { arabic, chinese, english } from "./translations";
import { expenseSettingsCopy } from "./expense-settings-copy";
import { recordCopy } from "./records-copy";

export const languages = {
  en: { label: "English", direction: "ltr" },
  ar: { label: "العربية", direction: "rtl" },
  "zh-Hans": { label: "简体中文", direction: "ltr" },
} as const;
export type Language = keyof typeof languages;
const preferenceKey = "jahez.office.language";

export function officeLanguage(value: string | undefined): Language {
  return value === "ar" || value === "zh-Hans" ? value : "en";
}

export function savedLanguage() {
  try {
    return officeLanguage(localStorage.getItem(preferenceKey) ?? undefined);
  } catch {
    return "en";
  }
}

function applyLanguage(value: string) {
  const language = officeLanguage(value);
  document.documentElement.lang = language;
  document.documentElement.dir = languages[language].direction;
}

export function rememberBrowserLanguage(language: Language) {
  try {
    localStorage.setItem(preferenceKey, language);
  } catch {
    // The language can still change when browser storage is disabled.
  }
}

export async function initLanguage() {
  const language = savedLanguage();
  await i18n.use(initReactI18next).init({
    lng: language,
    fallbackLng: "en",
    supportedLngs: Object.keys(languages),
    resources: {
      en: { translation: { ...english, ...recordCopy(0), ...expenseSettingsCopy(0), ...accessSettingsCopy(0), ...reportCopy(0), ...importCopy(0), ...reviewCopy(0), ...reviewDetailCopy(0), ...approvalCopy(0), ...staffCopy(0), ...documentDeliveryCopy(0), ...passwordCopy(0), ...accountSecurityCopy(0), ...workspaceCopy(0), ...invitationCopy(0), ...mfaCopy(0) } },
      ar: { translation: { ...arabic, ...recordCopy(1), ...expenseSettingsCopy(1), ...accessSettingsCopy(1), ...reportCopy(1), ...importCopy(1), ...reviewCopy(1), ...reviewDetailCopy(1), ...approvalCopy(1), ...staffCopy(1), ...documentDeliveryCopy(1), ...passwordCopy(1), ...accountSecurityCopy(1), ...workspaceCopy(1), ...invitationCopy(1), ...mfaCopy(1) } },
      "zh-Hans": { translation: { ...chinese, ...recordCopy(2), ...expenseSettingsCopy(2), ...accessSettingsCopy(2), ...reportCopy(2), ...importCopy(2), ...reviewCopy(2), ...reviewDetailCopy(2), ...approvalCopy(2), ...staffCopy(2), ...documentDeliveryCopy(2), ...passwordCopy(2), ...accountSecurityCopy(2), ...workspaceCopy(2), ...invitationCopy(2), ...mfaCopy(2) } },
    },
    interpolation: { escapeValue: false },
  });
  applyLanguage(language);
  i18n.on("languageChanged", applyLanguage);
}
