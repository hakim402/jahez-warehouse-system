const copy = {
  accountPassword: ['Password and security', 'كلمة المرور والأمان', '密码与安全'],
  changePassword: ['Change password', 'تغيير كلمة المرور', '修改密码'],
  passwordChangeSignOut: ['You’ll be signed out on all devices after changing your password.', 'سيتم تسجيل خروجك من جميع الأجهزة بعد تغيير كلمة المرور.', '修改密码后，您将在所有设备上退出登录。'],
  confirmNewPassword: ['Confirm new password', 'تأكيد كلمة المرور الجديدة', '确认新密码'],
  passwordLengthHint: ['Use 12 to 128 characters.', 'استخدم من ١٢ إلى ١٢٨ حرفًا.', '请使用 12 至 128 个字符。'],
  passwordsDoNotMatch: ['The passwords do not match.', 'كلمتا المرور غير متطابقتين.', '两次输入的密码不一致。'],
  currentPasswordInvalid: ['The current password is incorrect.', 'كلمة المرور الحالية غير صحيحة.', '当前密码不正确。'],
  passwordUnchanged: ['Choose a different password.', 'اختر كلمة مرور مختلفة.', '请选择不同的密码。'],
  passwordUpdateFailed: ['Could not update your password. Try again.', 'تعذّر تحديث كلمة المرور. حاول مرة أخرى.', '无法更新密码，请重试。'],
  forgotPassword: ['Forgot password?', 'هل نسيت كلمة المرور؟', '忘记密码？'],
  forgotPasswordTitle: ['Forgot password', 'نسيت كلمة المرور', '找回密码'],
  passwordRecoveryHelp: ['Enter your verified sign-in email. If you need help, contact your company owner.', 'أدخل بريدك الإلكتروني المُتحقق منه لتسجيل الدخول. إذا احتجت إلى مساعدة، فتواصل مع مالك الشركة.', '请输入已验证的登录邮箱。如需帮助，请联系公司所有者。'],
  passwordRecoveryAccepted: ['If this email is eligible for recovery, you’ll receive a reset link when email delivery is available.', 'إذا كان هذا البريد مؤهلاً للاسترداد، فسيصلك رابط إعادة التعيين عند توفر إرسال البريد الإلكتروني.', '如果此邮箱符合找回条件，邮件服务可用时您将收到重置链接。'],
  passwordRecoveryFailed: ['Could not request a reset link. Try again.', 'تعذّر طلب رابط إعادة التعيين. حاول مرة أخرى.', '无法申请重置链接，请重试。'],
  sendPasswordReset: ['Send reset link', 'إرسال رابط إعادة التعيين', '发送重置链接'],
  sendingPasswordReset: ['Requesting link…', 'جارٍ طلب الرابط…', '正在申请链接…'],
  backToSignIn: ['Back to sign in', 'العودة إلى تسجيل الدخول', '返回登录'],
  resetPasswordTitle: ['Reset password', 'إعادة تعيين كلمة المرور', '重置密码'],
  passwordResetComplete: ['Password reset', 'تمت إعادة تعيين كلمة المرور', '密码已重置'],
  passwordResetSignIn: ['Sign in with your new password.', 'سجّل الدخول باستخدام كلمة المرور الجديدة.', '请使用新密码登录。'],
  passwordResetLinkInvalid: ['This link is invalid or has expired.', 'هذا الرابط غير صالح أو انتهت صلاحيته.', '此链接无效或已过期。'],
  requestNewPasswordLink: ['Request a new link', 'طلب رابط جديد', '申请新链接'],
} as const;

export function passwordCopy(column: 0 | 1 | 2) {
  return Object.fromEntries(Object.entries(copy).map(([key, values]) => [key, values[column]]));
}
