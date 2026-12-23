import { BellRing, CircleCheck, ClipboardList, Clock, Mail, MessageSquareReply, PackageCheck, Truck, UserCheck } from 'lucide-react';
import type { StaffNotification } from './inbox-api';

export const noticeIcons = {
  worker_document: ClipboardList, submitted: PackageCheck, returned: MessageSquareReply, replied: MessageSquareReply,
  approved: CircleCheck, reassigned: UserCheck, unread: BellRing, overdue: Clock, message: Mail, dispatch: Truck,
};

export function notificationPath(id: string) {
  return '/inbox?notification=' + encodeURIComponent(id);
}

export function messageLabel(item: StaffNotification, kindLabel: string) {
  return item.kind === 'message' ? item.subject || kindLabel : kindLabel;
}
