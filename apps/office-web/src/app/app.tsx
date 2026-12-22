import { lazy, useEffect } from "react";
import { QueryClientProvider } from "@tanstack/react-query";
import { Direction } from "radix-ui";
import { useTranslation } from "react-i18next";
import { BrowserRouter, Navigate, Outlet, Route, Routes, useLocation, useParams } from "react-router";
import { AcceptInvitationPage } from "../features/auth/pages/sign-in/AcceptInvitationPage";
import { ForgotPasswordPage, ResetPasswordPage } from "../features/auth/pages/sign-in/PasswordRecoveryPages";
import { SignInPage } from "../features/auth/pages/sign-in/SignInPage";
import { DashboardPage } from "../features/dashboard/pages/overview/DashboardPage";
import { languages, officeLanguage, savedLanguage } from "./i18n";
import { catalogSections } from "../features/catalog/catalog-sections";
import { previousReviewQueuePath, reviewQueuePath } from "../features/receiving/reviews/review-paths";
import { OfficeShell } from "./OfficeShell";
import { queryClient } from "./query-client";
import { useWorkspace } from "./workspace-preferences";
import { useSession, watchIdleSession } from "./session";

const TrashPage = lazy(() => import('../features/trash/TrashPage'));
const InboxPage = lazy(() => import('../features/notifications/InboxPage'));
const ImportsPage = lazy(() => import('../features/imports/pages/ImportsPage'));
const ImportDetailPage = lazy(() => import('../features/imports/pages/ImportDetailPage'));
const ReportsPage = lazy(() => import('../features/reports/pages/ReportsPage'));
const ExpensesPage = lazy(() => import('../features/expenses/pages/ExpensesPage'));
const ExpenseCategoriesPage = lazy(() => import('../features/expenses/pages/ExpenseCategoriesPage'));
const SettingsPage = lazy(() => import('../features/settings/pages/SettingsPage'));

const ReceivingPage = lazy(
  () => import("../features/receiving/pages/ReceivingPage"),
);
const ReviewQueuePage = lazy(
  () => import("../features/receiving/reviews/ReviewQueues"),
);
const ReviewDetailPage = lazy(() => import("../features/receiving/reviews/ReviewDetailPage"));
const ReceiptDetailPage = lazy(
  () => import("../features/receiving/pages/receipt-detail/ReceiptDetailPage"),
);
const DispatchHistoryPage = lazy(
  () => import("../features/dispatch/pages/dispatch-history/DispatchHistoryPage"),
);
const DispatchDetailPage = lazy(
  () => import("../features/dispatch/pages/dispatch-detail/DispatchDetailPage"),
);
const InventoryPage = lazy(() => import('../features/stock/pages/InventoryPage'));

const OrderListPage = lazy(
  () => import("../features/orders/pages/order-list/OrderListPage"),
);
const OrderDetailPage = lazy(
  () => import("../features/orders/pages/order-detail/OrderDetailPage"),
);
const OrderEditorPage = lazy(
  () => import("../features/orders/pages/order-editor/OrderEditorPage"),
);
const CatalogPage = lazy(
  () => import("../features/catalog/pages/catalog/CatalogPage"),
);

function RequireSession() {
  const { t } = useTranslation();
  const { restoring, session } = useSession();
  const location = useLocation();
  if (restoring)
    return (
      <main className="session-status" role="status">
        {t("loadingSession")}
      </main>
    );
  if (session) return <Outlet />;
  const { pathname, search, hash } = location;
  return <Navigate to="/sign-in" replace state={{ returnTo: { pathname, search, hash } }} />;
}

function LegacyReviewRedirect() {
  const { reviewId } = useParams();
  const { search, hash, state } = useLocation();
  const pathname = reviewId ? reviewQueuePath + '/' + encodeURIComponent(reviewId) : reviewQueuePath;
  return <Navigate to={{ pathname, search, hash }} replace state={state} />;
}

function WorkspaceLanguage() {
  const { i18n } = useTranslation();
  const { session } = useSession();
  const workspace = useWorkspace();
  const language = workspace.data?.language;
  useEffect(() => {
    if (session && workspace.isPending) return;
    const next = language ?? savedLanguage();
    if (i18n.resolvedLanguage !== next) void i18n.changeLanguage(next);
  }, [i18n, language, session?.sessionId, workspace.isPending]);
  return null;
}

export function App() {
  const { i18n } = useTranslation();
  const { restoring, session } = useSession();
  const activeSessionId = restoring ? undefined : session?.sessionId;
  useEffect(
    () => (activeSessionId ? watchIdleSession() : undefined),
    [activeSessionId],
  );

  return (
    <QueryClientProvider client={queryClient}>
      <WorkspaceLanguage />
      <Direction.Provider
        dir={languages[officeLanguage(i18n.resolvedLanguage)].direction}
      >
        <BrowserRouter>
          <Routes>
            <Route path="/sign-in" element={<SignInPage />} />
            <Route path="/forgot-password" element={<ForgotPasswordPage />} />
            <Route path="/reset-password" element={<ResetPasswordPage />} />
            <Route path="/accept-invitation" element={<AcceptInvitationPage />} />
            <Route element={<RequireSession />}>
              <Route element={<OfficeShell />}>
                <Route index element={<DashboardPage />} />
                <Route path="inbox" element={<InboxPage />} />
                <Route path="orders" element={<OrderListPage />} />
                <Route path="orders/new" element={<OrderEditorPage />} />
                <Route path="orders/:orderId" element={<OrderDetailPage />} />
                <Route
                  path="orders/:orderId/edit"
                  element={<OrderEditorPage />}
                />
                <Route path="receiving" element={<ReceivingPage />} />
                <Route path={reviewQueuePath} element={<ReviewQueuePage />} />
                <Route path={reviewQueuePath + '/:reviewId'} element={<ReviewDetailPage />} />
                <Route path={previousReviewQueuePath} element={<LegacyReviewRedirect />} />
                <Route path={previousReviewQueuePath + '/:reviewId'} element={<LegacyReviewRedirect />} />
                <Route path="receipts/:receiptId" element={<ReceiptDetailPage />} />
                <Route path="inventory" element={<InventoryPage />} />
                <Route path="dispatch" element={<DispatchHistoryPage />} />
                <Route path="dispatch/:dispatchId" element={<DispatchDetailPage />} />
                <Route path="trash" element={session?.user.role === 'owner' ? <TrashPage /> : <Navigate to="/" replace />} />
                <Route path="catalog" element={<Navigate to={catalogSections[0].to} replace />} />
                {catalogSections.map(section => <Route key={section.kind} path={section.to}
                  element={<CatalogPage key={section.kind} section={section} />} />)}
                <Route path="imports" element={<ImportsPage />} />
                <Route path="imports/:importId" element={<ImportDetailPage />} />
                <Route path="reports" element={<ReportsPage />} />
                <Route path="expenses" element={<ExpensesPage />} />
                <Route path="expenses/categories" element={session?.user.role === 'owner' ? <ExpenseCategoriesPage /> : <Navigate to="/expenses" replace />} />
                <Route path="settings" element={<SettingsPage />} />
              </Route>
              <Route path="*" element={<Navigate to="/" replace />} />
            </Route>
          </Routes>
        </BrowserRouter>
      </Direction.Provider>
    </QueryClientProvider>
  );
}
