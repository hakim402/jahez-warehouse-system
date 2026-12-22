const copy = {
  workspacePreferences: ['Workspace preferences', 'تفضيلات مساحة العمل', '工作区偏好'],
  switchWarehouse: ['Switch warehouse', 'تبديل المستودع', '切换仓库'],
  defaultWarehouse: ['Default warehouse', 'المستودع الافتراضي', '默认仓库'],
  automaticWarehouse: ['Automatic', 'تلقائي', '自动选择'],
  startPage: ['Start page', 'صفحة البدء', '起始页面'],
  browserLanguage: ['Use sign-in language', 'استخدام لغة تسجيل الدخول', '使用登录页语言'],
  personalBrowserAlerts: ['Browser alerts', 'تنبيهات المتصفح', '浏览器提醒'],
  personalBrowserAlertsHelp: ['Enable alerts in the inbox on each browser you use.', 'فعّل التنبيهات من صندوق الوارد في كل متصفح تستخدمه.', '请在每个浏览器的收件箱中启用提醒。'],
  personalAlertsAllowed: ['Allow on enabled browsers', 'السماح للمتصفحات المفعّلة', '允许已启用的浏览器'],
  personalAlertsOff: ['Off on all browsers', 'إيقاف في جميع المتصفحات', '在所有浏览器关闭'],
  savePreferences: ['Save preferences', 'حفظ التفضيلات', '保存偏好'],
  workspaceSaved: ['Preferences saved.', 'تم حفظ التفضيلات.', '偏好已保存。'],
  workspaceSaveFailed: ['Could not save preferences. Try again.', 'تعذّر حفظ التفضيلات. حاول مرة أخرى.', '无法保存偏好，请重试。'],
  staffPush_preferences_off: ['Off in preferences', 'متوقفة في التفضيلات', '已在偏好中关闭'],
  staffPushPreferencesHelp: ['Allow browser alerts in Workspace preferences to enable them here.', 'اسمح بتنبيهات المتصفح في تفضيلات مساحة العمل لتفعيلها هنا.', '请先在工作区偏好中允许浏览器提醒。'],
} as const;

export function workspaceCopy(column: 0 | 1 | 2) {
  return Object.fromEntries(Object.entries(copy).map(([key, values]) => [key, values[column]]));
}
