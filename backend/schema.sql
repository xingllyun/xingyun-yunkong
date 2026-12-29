-- 星云云控 数据库结构（MySQL 8 / MariaDB 10.5+）
-- 由 /install 可视化安装向导自动导入，无需手动执行

SET NAMES utf8mb4;
SET FOREIGN_KEY_CHECKS = 0;

CREATE TABLE IF NOT EXISTS `admins` (
  `id` INT UNSIGNED NOT NULL AUTO_INCREMENT,
  `username` VARCHAR(64) NOT NULL,
  `email` VARCHAR(190) NOT NULL,
  `password_hash` VARCHAR(255) NOT NULL,
  `created_at` DATETIME NOT NULL,
  `last_login_at` DATETIME NULL,
  PRIMARY KEY (`id`),
  UNIQUE KEY `uk_admins_username` (`username`),
  UNIQUE KEY `uk_admins_email` (`email`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS `users` (
  `id` INT UNSIGNED NOT NULL AUTO_INCREMENT,
  `email` VARCHAR(190) NOT NULL,
  `password_hash` VARCHAR(255) NOT NULL,
  `nickname` VARCHAR(64) NOT NULL DEFAULT '',
  `status` ENUM('active','disabled') NOT NULL DEFAULT 'active',
  `created_at` DATETIME NOT NULL,
  `last_login_at` DATETIME NULL,
  PRIMARY KEY (`id`),
  UNIQUE KEY `uk_users_email` (`email`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS `email_codes` (
  `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  `email` VARCHAR(190) NOT NULL,
  `purpose` ENUM('register','reset_password') NOT NULL,
  `code_hash` CHAR(64) NOT NULL,
  `expires_at` DATETIME NOT NULL,
  `attempts` TINYINT UNSIGNED NOT NULL DEFAULT 0,
  `ip` VARCHAR(45) NOT NULL DEFAULT '',
  `created_at` DATETIME NOT NULL,
  `used_at` DATETIME NULL,
  PRIMARY KEY (`id`),
  KEY `idx_codes_email` (`email`,`purpose`,`created_at`),
  KEY `idx_codes_ip` (`ip`,`created_at`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS `user_tokens` (
  `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  `user_id` INT UNSIGNED NOT NULL,
  `token_hash` CHAR(64) NOT NULL,
  `device_name` VARCHAR(120) NOT NULL DEFAULT '',
  `ip` VARCHAR(45) NOT NULL DEFAULT '',
  `expires_at` DATETIME NOT NULL,
  `created_at` DATETIME NOT NULL,
  `last_used_at` DATETIME NULL,
  PRIMARY KEY (`id`),
  UNIQUE KEY `uk_user_tokens_hash` (`token_hash`),
  KEY `idx_user_tokens_user` (`user_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS `channels` (
  `id` INT UNSIGNED NOT NULL AUTO_INCREMENT,
  `slug` VARCHAR(64) NOT NULL,
  `name` VARCHAR(100) NOT NULL,
  `enabled` TINYINT(1) NOT NULL DEFAULT 1,
  `created_at` DATETIME NOT NULL,
  `updated_at` DATETIME NULL DEFAULT NULL,
  PRIMARY KEY (`id`),
  UNIQUE KEY `uk_channels_slug` (`slug`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS `apps` (
  `id` INT UNSIGNED NOT NULL AUTO_INCREMENT,
  `bundle_id` VARCHAR(190) NOT NULL,
  `name` VARCHAR(150) NOT NULL DEFAULT '',
  `version` VARCHAR(32) NOT NULL DEFAULT '',
  `build` VARCHAR(32) NOT NULL DEFAULT '',
  `channel` VARCHAR(64) NOT NULL DEFAULT 'default',
  `icon_url` VARCHAR(500) NOT NULL DEFAULT '',
  `remark` VARCHAR(255) NOT NULL DEFAULT '',
  `announcement_enabled` TINYINT(1) NOT NULL DEFAULT 0,
  `update_enabled` TINYINT(1) NOT NULL DEFAULT 0,
  `stats_enabled` TINYINT(1) NOT NULL DEFAULT 1,
  `created_at` DATETIME NOT NULL,
  `updated_at` DATETIME NOT NULL,
  PRIMARY KEY (`id`),
  UNIQUE KEY `uk_apps_bundle` (`bundle_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS `announcements` (
  `id` INT UNSIGNED NOT NULL AUTO_INCREMENT,
  `app_id` INT UNSIGNED NOT NULL,
  `title` VARCHAR(200) NOT NULL DEFAULT '',
  `content` TEXT NULL,
  `mode` ENUM('toast','system','beautified','ios','browser','html') NOT NULL DEFAULT 'ios',
  `smart_reminder` TINYINT(1) NOT NULL DEFAULT 1,
  `cancelable` TINYINT(1) NOT NULL DEFAULT 1,
  `theme_color` VARCHAR(16) NOT NULL DEFAULT '#008577',
  `confirm_text` VARCHAR(60) NOT NULL DEFAULT '',
  `confirm_action` ENUM('none','close','open_url','copy') NOT NULL DEFAULT 'close',
  `confirm_url` VARCHAR(500) NOT NULL DEFAULT '',
  `cancel_text` VARCHAR(60) NOT NULL DEFAULT '',
  `cancel_action` ENUM('none','close','open_url','copy') NOT NULL DEFAULT 'none',
  `cancel_url` VARCHAR(500) NOT NULL DEFAULT '',
  `extra_text` VARCHAR(60) NOT NULL DEFAULT '',
  `extra_action` ENUM('none','close','open_url','copy') NOT NULL DEFAULT 'none',
  `extra_url` VARCHAR(500) NOT NULL DEFAULT '',
  `enabled` TINYINT(1) NOT NULL DEFAULT 1,
  `created_at` DATETIME NOT NULL,
  `updated_at` DATETIME NOT NULL,
  PRIMARY KEY (`id`),
  KEY `idx_ann_app` (`app_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS `app_updates` (
  `id` INT UNSIGNED NOT NULL AUTO_INCREMENT,
  `app_id` INT UNSIGNED NOT NULL,
  `title` VARCHAR(200) NOT NULL DEFAULT '',
  `content` TEXT NULL,
  `version` VARCHAR(32) NOT NULL DEFAULT '',
  `build` VARCHAR(32) NOT NULL DEFAULT '',
  `download_url` VARCHAR(500) NOT NULL DEFAULT '',
  `force_update` TINYINT(1) NOT NULL DEFAULT 0,
  `cancelable` TINYINT(1) NOT NULL DEFAULT 1,
  `confirm_text` VARCHAR(60) NOT NULL DEFAULT '立即更新',
  `confirm_action` ENUM('none','close','open_url','copy') NOT NULL DEFAULT 'open_url',
  `confirm_url` VARCHAR(500) NOT NULL DEFAULT '',
  `cancel_text` VARCHAR(60) NOT NULL DEFAULT '',
  `cancel_action` ENUM('none','close','open_url','copy') NOT NULL DEFAULT 'none',
  `cancel_url` VARCHAR(500) NOT NULL DEFAULT '',
  `extra_text` VARCHAR(60) NOT NULL DEFAULT '',
  `extra_action` ENUM('none','close','open_url','copy') NOT NULL DEFAULT 'none',
  `extra_url` VARCHAR(500) NOT NULL DEFAULT '',
  `enabled` TINYINT(1) NOT NULL DEFAULT 1,
  `created_at` DATETIME NOT NULL,
  `updated_at` DATETIME NOT NULL,
  PRIMARY KEY (`id`),
  KEY `idx_upd_app` (`app_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS `devices` (
  `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  `device_id` VARCHAR(64) NOT NULL,
  `app_id` INT UNSIGNED NOT NULL,
  `stat_date` DATE NOT NULL,
  `version` VARCHAR(32) NOT NULL DEFAULT '',
  `build` VARCHAR(32) NOT NULL DEFAULT '',
  `channel` VARCHAR(64) NOT NULL DEFAULT '',
  `ip` VARCHAR(45) NOT NULL DEFAULT '',
  `first_seen_at` DATETIME NOT NULL,
  `last_seen_at` DATETIME NOT NULL,
  PRIMARY KEY (`id`),
  UNIQUE KEY `uk_devices_day` (`device_id`,`app_id`,`stat_date`),
  KEY `idx_devices_app_date` (`app_id`,`stat_date`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS `events` (
  `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  `app_id` INT UNSIGNED NULL,
  `device_id` VARCHAR(64) NOT NULL DEFAULT '',
  `event_type` VARCHAR(64) NOT NULL,
  `payload` TEXT NULL,
  `ip` VARCHAR(45) NOT NULL DEFAULT '',
  `created_at` DATETIME NOT NULL,
  PRIMARY KEY (`id`),
  KEY `idx_events_app` (`app_id`,`created_at`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS `changelogs` (
  `id` INT UNSIGNED NOT NULL AUTO_INCREMENT,
  `version` VARCHAR(32) NOT NULL,
  `title` VARCHAR(200) NOT NULL,
  `summary` VARCHAR(500) NOT NULL DEFAULT '',
  `content` MEDIUMTEXT NULL,
  `content_format` ENUM('markdown','html') NOT NULL DEFAULT 'markdown',
  `cover_url` VARCHAR(500) NOT NULL DEFAULT '',
  `released_at` DATE NOT NULL,
  `pinned` TINYINT(1) NOT NULL DEFAULT 0,
  `status` ENUM('published','hidden') NOT NULL DEFAULT 'published',
  `created_at` DATETIME NOT NULL,
  `updated_at` DATETIME NOT NULL,
  PRIMARY KEY (`id`),
  KEY `idx_changelogs_status` (`status`,`pinned`,`released_at`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS `help_docs` (
  `id` INT UNSIGNED NOT NULL AUTO_INCREMENT,
  `title` VARCHAR(200) NOT NULL,
  `category` VARCHAR(64) NOT NULL DEFAULT '通用',
  `content` MEDIUMTEXT NULL,
  `content_format` ENUM('markdown','html') NOT NULL DEFAULT 'markdown',
  `sort_order` INT NOT NULL DEFAULT 0,
  `status` ENUM('published','hidden') NOT NULL DEFAULT 'published',
  `created_at` DATETIME NOT NULL,
  `updated_at` DATETIME NOT NULL,
  PRIMARY KEY (`id`),
  KEY `idx_help_status` (`status`,`sort_order`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS `feedbacks` (
  `id` INT UNSIGNED NOT NULL AUTO_INCREMENT,
  `ticket_no` VARCHAR(32) NOT NULL,
  `user_id` INT UNSIGNED NOT NULL,
  `type` ENUM('bug','feature','other') NOT NULL DEFAULT 'other',
  `content` TEXT NOT NULL,
  `contact` VARCHAR(190) NOT NULL DEFAULT '',
  `status` ENUM('pending','processing','replied','closed') NOT NULL DEFAULT 'pending',
  `user_viewed_at` DATETIME NULL,
  `created_at` DATETIME NOT NULL,
  `updated_at` DATETIME NOT NULL,
  PRIMARY KEY (`id`),
  UNIQUE KEY `uk_feedbacks_ticket` (`ticket_no`),
  KEY `idx_feedbacks_user` (`user_id`),
  KEY `idx_feedbacks_status` (`status`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS `feedback_images` (
  `id` INT UNSIGNED NOT NULL AUTO_INCREMENT,
  `feedback_id` INT UNSIGNED NOT NULL,
  `path` VARCHAR(255) NOT NULL,
  `mime` VARCHAR(64) NOT NULL,
  `size` INT UNSIGNED NOT NULL DEFAULT 0,
  `created_at` DATETIME NOT NULL,
  PRIMARY KEY (`id`),
  KEY `idx_fbimg_feedback` (`feedback_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS `feedback_replies` (
  `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  `feedback_id` INT UNSIGNED NOT NULL,
  `admin_id` INT UNSIGNED NOT NULL,
  `content` TEXT NOT NULL,
  `created_at` DATETIME NOT NULL,
  PRIMARY KEY (`id`),
  KEY `idx_fbreply_feedback` (`feedback_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS `support_orders` (
  `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  `order_no` VARCHAR(40) NOT NULL,
  `user_id` INT UNSIGNED NOT NULL,
  `amount` DECIMAL(10,2) NOT NULL,
  `pay_type` VARCHAR(16) NOT NULL,
  `remark` VARCHAR(120) NOT NULL DEFAULT '',
  `status` ENUM('pending','paid','closed','refunded') NOT NULL DEFAULT 'pending',
  `epay_trade_no` VARCHAR(64) NOT NULL DEFAULT '',
  `notify_raw` TEXT NULL,
  `created_at` DATETIME NOT NULL,
  `paid_at` DATETIME NULL,
  PRIMARY KEY (`id`),
  UNIQUE KEY `uk_orders_no` (`order_no`),
  KEY `idx_orders_user` (`user_id`),
  KEY `idx_orders_status` (`status`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS `admin_sessions` (
  `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  `admin_id` INT UNSIGNED NOT NULL,
  `token_hash` CHAR(64) NOT NULL,
  `ip` VARCHAR(45) NOT NULL DEFAULT '',
  `user_agent` VARCHAR(255) NOT NULL DEFAULT '',
  `expires_at` DATETIME NOT NULL,
  `created_at` DATETIME NOT NULL,
  PRIMARY KEY (`id`),
  UNIQUE KEY `uk_admin_sessions_hash` (`token_hash`),
  KEY `idx_admin_sessions_admin` (`admin_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS `settings` (
  `key` VARCHAR(100) NOT NULL,
  `value` TEXT NULL,
  PRIMARY KEY (`key`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS `admin_logs` (
  `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  `admin_id` INT UNSIGNED NOT NULL DEFAULT 0,
  `action` VARCHAR(100) NOT NULL,
  `detail` VARCHAR(500) NOT NULL DEFAULT '',
  `ip` VARCHAR(45) NOT NULL DEFAULT '',
  `created_at` DATETIME NOT NULL,
  PRIMARY KEY (`id`),
  KEY `idx_admin_logs_time` (`created_at`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS `rate_limits` (
  `bucket` VARCHAR(190) NOT NULL,
  `hits` INT UNSIGNED NOT NULL DEFAULT 0,
  `reset_at` INT UNSIGNED NOT NULL DEFAULT 0,
  PRIMARY KEY (`bucket`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

SET FOREIGN_KEY_CHECKS = 1;

INSERT IGNORE INTO `channels` (`slug`,`name`,`enabled`,`created_at`) VALUES ('default','默认渠道',1,NOW());
INSERT IGNORE INTO `settings` (`key`,`value`) VALUES
  ('site_name','星云云控'),
  ('site_url','https://ios.iocc.uno'),
  ('api_url','https://ios.iocc.uno/api'),
  ('mail_enabled','0'),
  ('mail_driver','smtp'),
  ('mail_host',''),
  ('mail_port','465'),
  ('mail_user',''),
  ('mail_pass',''),
  ('mail_secure','ssl'),
  ('mail_from',''),
  ('mail_from_name','星云云控'),
  ('epay_enabled','0'),
  ('epay_gateway',''),
  ('epay_pid',''),
  ('epay_key',''),
  ('epay_channels','alipay,wxpay,qqpay'),
  ('epay_min_amount','1'),
  ('register_enabled','1');
