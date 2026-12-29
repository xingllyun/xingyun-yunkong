<?php
declare(strict_types=1);

use App\Controllers\AdminApiController;
use App\Controllers\AppContentController;
use App\Controllers\AuthController;
use App\Controllers\ClientController;

/**
 * API 路由表：'METHOD /path' => [控制器, 方法]
 */
return [
    'GET /api/health' => [ClientController::class, 'health'],

    // App 用户认证
    'POST /api/auth/send-code' => [AuthController::class, 'sendCode'],
    'POST /api/auth/register' => [AuthController::class, 'register'],
    'POST /api/auth/login' => [AuthController::class, 'login'],
    'POST /api/auth/logout' => [AuthController::class, 'logout'],
    'GET /api/auth/me' => [AuthController::class, 'me'],
    'POST /api/auth/reset-password' => [AuthController::class, 'resetPassword'],

    // App 内容与反馈
    'GET /api/app/changelogs' => [AppContentController::class, 'changelogs'],
    'GET /api/app/changelogs/{id}' => [AppContentController::class, 'changelog'],
    'GET /api/app/help' => [AppContentController::class, 'helpList'],
    'GET /api/app/help/{id}' => [AppContentController::class, 'helpDoc'],
    'GET /api/app/feedback' => [AppContentController::class, 'feedbackList'],
    'POST /api/app/feedback' => [AppContentController::class, 'feedbackCreate'],
    'GET /api/app/feedback/{id}' => [AppContentController::class, 'feedbackDetail'],
    'GET /api/app/support/config' => [AppContentController::class, 'supportConfig'],
    'POST /api/app/support/order' => [AppContentController::class, 'supportOrderCreate'],
    'GET /api/app/support/orders' => [AppContentController::class, 'supportOrders'],
    'GET /api/app/support/order/{order_no}' => [AppContentController::class, 'supportOrder'],

    // 易支付回调
    'POST /api/pay/epay/notify' => [ClientController::class, 'notify'],
    'GET /api/pay/epay/return' => [ClientController::class, 'payReturn'],

    // 注入客户端
    'GET /api/app/config' => [ClientController::class, 'config'],
    'POST /api/app/event' => [ClientController::class, 'event'],

    // 管理员
    'POST /api/admin/login' => [AdminApiController::class, 'login'],
    'POST /api/admin/logout' => [AdminApiController::class, 'logout'],
    'GET /api/admin/dashboard' => [AdminApiController::class, 'dashboard'],
    'GET /api/admin/apps' => [AdminApiController::class, 'appsIndex'],
    'POST /api/admin/apps' => [AdminApiController::class, 'appsCreate'],
    'PUT /api/admin/apps/{id}' => [AdminApiController::class, 'appsUpdate'],
    'DELETE /api/admin/apps/{id}' => [AdminApiController::class, 'appsDelete'],
    'GET /api/admin/channels' => [AdminApiController::class, 'channelsIndex'],
    'POST /api/admin/channels' => [AdminApiController::class, 'channelsCreate'],
    'PUT /api/admin/channels/{id}' => [AdminApiController::class, 'channelsUpdate'],
    'DELETE /api/admin/channels/{id}' => [AdminApiController::class, 'channelsDelete'],
    'GET /api/admin/announcements' => [AdminApiController::class, 'announcementsIndex'],
    'POST /api/admin/announcements' => [AdminApiController::class, 'announcementsCreate'],
    'PUT /api/admin/announcements/{id}' => [AdminApiController::class, 'announcementsUpdate'],
    'DELETE /api/admin/announcements/{id}' => [AdminApiController::class, 'announcementsDelete'],
    'GET /api/admin/updates' => [AdminApiController::class, 'updatesIndex'],
    'POST /api/admin/updates' => [AdminApiController::class, 'updatesCreate'],
    'PUT /api/admin/updates/{id}' => [AdminApiController::class, 'updatesUpdate'],
    'DELETE /api/admin/updates/{id}' => [AdminApiController::class, 'updatesDelete'],
    'GET /api/admin/stats/apps' => [AdminApiController::class, 'statsApps'],
    'GET /api/admin/events' => [AdminApiController::class, 'eventsIndex'],
    'GET /api/admin/users' => [AdminApiController::class, 'usersIndex'],
    'PUT /api/admin/users/{id}/status' => [AdminApiController::class, 'userStatus'],
    'GET /api/admin/settings/email' => [AdminApiController::class, 'emailSettings'],
    'PUT /api/admin/settings/email' => [AdminApiController::class, 'emailSettingsUpdate'],
    'POST /api/admin/test-email' => [AdminApiController::class, 'testEmail'],
    'GET /api/admin/changelogs' => [AdminApiController::class, 'changelogsIndex'],
    'POST /api/admin/changelogs' => [AdminApiController::class, 'changelogsCreate'],
    'PUT /api/admin/changelogs/{id}' => [AdminApiController::class, 'changelogsUpdate'],
    'DELETE /api/admin/changelogs/{id}' => [AdminApiController::class, 'changelogsDelete'],
    'GET /api/admin/help' => [AdminApiController::class, 'helpIndex'],
    'POST /api/admin/help' => [AdminApiController::class, 'helpCreate'],
    'PUT /api/admin/help/{id}' => [AdminApiController::class, 'helpUpdate'],
    'DELETE /api/admin/help/{id}' => [AdminApiController::class, 'helpDelete'],
    'GET /api/admin/feedbacks' => [AdminApiController::class, 'feedbacksIndex'],
    'GET /api/admin/feedbacks/{id}' => [AdminApiController::class, 'feedbackDetail'],
    'POST /api/admin/feedbacks/{id}/reply' => [AdminApiController::class, 'feedbackReply'],
    'PUT /api/admin/feedbacks/{id}/status' => [AdminApiController::class, 'feedbackStatus'],
    'GET /api/admin/settings/epay' => [AdminApiController::class, 'epaySettings'],
    'PUT /api/admin/settings/epay' => [AdminApiController::class, 'epaySettingsUpdate'],
    'GET /api/admin/support/orders' => [AdminApiController::class, 'supportOrders'],
    'GET /api/admin/settings' => [AdminApiController::class, 'settingsGet'],
    'PUT /api/admin/settings' => [AdminApiController::class, 'settingsUpdate'],
    'GET /api/admin/logs' => [AdminApiController::class, 'logsIndex'],
];
