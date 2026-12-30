'use strict';
'require view';
'require form';
'require rpc';
'require ui';

const callClearNow = rpc.declare({
	object: 'luci.ax6-maint',
	method: 'clear_now',
	expect: { '': {} }
});

return view.extend({
	render: function () {
		let m, s, o;

		m = new form.Map('ax6-maint', '定时维护', '管理路由器定时重启与定时清日志（默认全部关闭，不写定时任务）。');

		s = m.section(form.NamedSection, 'reboot', 'reboot', '定时重启');

		o = s.option(form.Flag, 'enabled', '启用定时重启', '默认关闭。启用后将按 Cron 表达式定时同步并重启路由器。');
		o.default = '0';
		o.rmempty = false;

		o = s.option(form.Value, 'cron', 'Cron 计划', '标准 5 段 Cron 表达式（分 时 日 月 周）。');
		o.default = '0 4 * * 1';
		o.rmempty = false;
		o.retain = true;
		o.value('0 4 * * 1', '每周一 04:00 (0 4 * * 1)');
		o.value('0 4 * * 0', '每周日 04:00 (0 4 * * 0)');
		o.value('0 4 * * *', '每天 04:00 (0 4 * * *)');
		o.depends('enabled', '1');

		s = m.section(form.NamedSection, 'logclear', 'logclear', '定时清日志');

		o = s.option(form.Flag, 'enabled', '启用定时清日志', '默认关闭。启用后按计划清理超过阈值的系统/代理日志。');
		o.default = '0';
		o.rmempty = false;

		o = s.option(form.Value, 'cron', 'Cron 计划', '标准 5 段 Cron 表达式（分 时 日 月 周）。');
		o.default = '30 4 * * *';
		o.rmempty = false;
		o.retain = true;
		o.value('30 4 * * *', '每天 04:30 (30 4 * * *)');
		o.value('30 4 * * 0', '每周日 04:30 (30 4 * * 0)');
		o.depends('enabled', '1');

		o = s.option(form.Value, 'max_size_kb', '触发阈值（KB）', '单个日志文件达到该大小时截断清空（默认 1024 KB）。');
		o.datatype = 'uinteger';
		o.default = '1024';
		o.rmempty = false;
		o.retain = true;
		o.depends('enabled', '1');

		o = s.option(form.Flag, 'clear_syslog', '清理系统日志', '重启 logd 清空内存环形缓冲并清理 /tmp/log/*.log。');
		o.default = '1';
		o.rmempty = false;

		o = s.option(form.Flag, 'clear_nikki_log', '清理 Nikki RS 日志', '清理 /var/log/nikki-rs/{app,core,debug}.log。');
		o.default = '1';
		o.rmempty = false;

		o = s.option(form.Button, '_clear_now', '立即清理');
		o.inputstyle = 'action';
		o.inputtitle = '立即清理日志';
		o.onclick = function () {
			return callClearNow().then(function (res) {
				if (res && res.success) {
					ui.addNotification(null, E('p', '日志清理完成。'), 'info');
				} else {
					ui.addNotification(null, E('p', '日志清理执行失败。'), 'warning');
				}
			});
		};

		return m.render();
	}
});
