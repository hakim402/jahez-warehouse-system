const copy = {
  deviceBrowserOnPlatform: ['{{browser}} on {{platform}}', '{{browser}} على {{platform}}', '{{platform}} · {{browser}}'],
  signOutOtherSessions: ['Sign out other sessions', 'إنهاء الجلسات الأخرى', '退出其他会话'],
  confirmOtherSessionsSignOut: ['Sign out of other sessions?', 'هل تريد إنهاء الجلسات الأخرى؟', '退出其他会话？'],
  signOutOtherSessionsHelp: ['You’ll stay signed in to this session. Other sessions for your account will end.', 'ستبقى هذه الجلسة نشطة. ستنتهي جميع الجلسات الأخرى لحسابك.', '当前会话会保持登录，您账户的其他会话将结束。'],
  otherSessionsSignedOut: ['Other sessions signed out ({{count}}).', 'تم إنهاء الجلسات الأخرى ({{count}}).', '已退出其他会话（{{count}} 个）。'],
  noOtherSessions: ['There are no other active sessions.', 'لا توجد جلسات نشطة أخرى.', '没有其他活跃会话。'],
  otherSessionsFailed: ['Could not sign out other sessions. Try again.', 'تعذّر إنهاء الجلسات الأخرى. حاول مرة أخرى.', '无法退出其他会话，请重试。'],
  accountActivity: ['Account activity', 'نشاط الحساب', '账户活动'],
  loadMoreActivity: ['Load older activity', 'تحميل النشاط الأقدم', '加载更早的活动'],
  noAccountActivity: ['No account activity yet.', 'لا يوجد نشاط للحساب بعد.', '暂无账户活动。'],
  activityProfileDetail: ['Profile', 'الملف الشخصي', '个人资料'],
  activityAccountCreated: ['Account created', 'تم إنشاء الحساب', '创建了账户'],
  activityAccountUpdated: ['Account access or details updated', 'تم تحديث صلاحيات الحساب أو تفاصيله', '更新了账户权限或资料'],
  activityNameUpdated: ['Display name updated', 'تم تحديث الاسم المعروض', '更新了显示名称'],
  activityPhotoUpdated: ['Profile photo updated', 'تم تحديث صورة الملف الشخصي', '更新了头像'],
  activityPhotoRemoved: ['Profile photo removed', 'تمت إزالة صورة الملف الشخصي', '移除了头像'],
  activityEmailVerified: ['Sign-in email verified', 'تم التحقق من بريد تسجيل الدخول', '验证了登录邮箱'],
  activityPasswordChanged: ['Password changed', 'تم تغيير كلمة المرور', '修改了密码'],
  activityPasswordRecovered: ['Password reset through email', 'تمت إعادة تعيين كلمة المرور عبر البريد الإلكتروني', '通过邮箱重置了密码'],
  activityPasswordResetByOwner: ['Password reset by an owner', 'أعاد أحد المالكين تعيين كلمة المرور', '公司所有者重置了密码'],
  activityOtherSessionsSignedOut: ['Other sessions signed out', 'تم إنهاء الجلسات الأخرى', '退出了其他会话'],
  activitySignedIn: ['Signed in', 'تم تسجيل الدخول', '已登录'],
  activitySignedOut: ['Signed out', 'تم تسجيل الخروج', '已退出登录'],
  activitySessionRevoked: ['Session signed out remotely', 'تم إنهاء الجلسة عن بُعد', '远程退出了会话'],
} as const;

export function accountSecurityCopy(column: 0 | 1 | 2) {
  return Object.fromEntries(Object.entries(copy).map(([key, labels]) => [key, labels[column]]));
}
