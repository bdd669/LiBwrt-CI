'use strict';
'require view';
'require rpc';
'require ui';
'require poll';

const callStatus = rpc.declare({
	object: 'luci.easytier',
	method: 'status',
	expect: { '': {} }
});

const callAction = rpc.declare({
	object: 'luci.easytier',
	method: 'action',
	params: ['op'],
	expect: { '': {} }
});

const callReadConfig = rpc.declare({
	object: 'luci.easytier',
	method: 'read_config',
	params: ['template'],
	expect: { '': {} }
});

const callWriteConfig = rpc.declare({
	object: 'luci.easytier',
	method: 'write_config',
	params: ['content'],
	expect: { '': {} }
});

return view.extend({
	load: function () {
		return Promise.all([
			callStatus(),
			callReadConfig(false)
		]);
	},

	updateStatusUI: function (st) {
		const runEl = document.getElementById('et-running');
		const enEl = document.getElementById('et-enabled');
		const cfgEl = document.getElementById('et-config-state');
		const verEl = document.getElementById('et-version');
		const bootBtn = document.getElementById('et-boot-btn');
		const runtimeBox = document.getElementById('et-runtime-box');
		const nodePre = document.getElementById('et-node-info');
		const peerPre = document.getElementById('et-peer-info');

		if (runEl) {
			runEl.textContent = st.running ? '运行中' : '未运行';
			runEl.style.color = st.running ? '#2e7d32' : '#c62828';
		}
		if (enEl) {
			enEl.textContent = st.enabled ? '已启用' : '未启用（默认关）';
			enEl.style.color = st.enabled ? '#2e7d32' : '#666';
		}
		if (cfgEl) {
			cfgEl.textContent = st.config_exists ? '已存在 (/etc/easytier/config.toml)' : '未创建（不预置配置）';
		}
		if (verEl) {
			verEl.textContent = st.version || '-';
		}
		if (bootBtn) {
			bootBtn.textContent = st.enabled ? '关闭开机自启' : '开启开机自启';
			bootBtn.dataset.nextOp = st.enabled ? 'disable' : 'enable';
		}
		if (runtimeBox) {
			runtimeBox.style.display = st.running ? '' : 'none';
		}
		if (nodePre) {
			nodePre.textContent = st.node_info || '(无输出)';
		}
		if (peerPre) {
			peerPre.textContent = st.peer_info || '(无输出)';
		}
	},

	runServiceOp: function (op) {
		const self = this;
		return callAction(op).then(function (res) {
			const msg = (res && res.message) ? res.message : (res && res.success ? '操作成功' : '操作失败');
			ui.addNotification(null, E('p', msg), (res && res.success) ? 'info' : 'warning');
			return callStatus().then(function (st) {
				self.updateStatusUI(st);
			});
		});
	},

	render: function (data) {
		const self = this;
		const st = data[0] || {};
		const cfg = data[1] || {};

		const textarea = E('textarea', {
			id: 'et-config-editor',
			class: 'cbi-input-textarea',
			rows: 22,
			spellcheck: 'false',
			style: 'width: 100%; font-family: monospace; font-size: 13px;',
			placeholder: '# 留空表示不创建 /etc/easytier/config.toml；可点击下方“载入路由器模板”后修改 REPLACE_ME_* 占位值再保存。'
		}, [cfg.content || '']);

		const bootBtn = E('button', {
			id: 'et-boot-btn',
			class: 'btn cbi-button cbi-button-action',
			'data-next-op': st.enabled ? 'disable' : 'enable',
			click: ui.createHandlerFn(this, function (ev) {
				const op = ev.currentTarget.dataset.nextOp || 'enable';
				return self.runServiceOp(op);
			})
		}, [st.enabled ? '关闭开机自启' : '开启开机自启']);

		const viewEl = E('div', { class: 'cbi-map' }, [
			E('h2', {}, ['EasyTier']),
			E('div', { class: 'cbi-map-descr' }, [
				'极简 EasyTier 组网管理（默认关闭、不预置密钥与配置）。RPC 强制仅监听 127.0.0.1:15888；透明代理已自动绕过 EasyTier 虚拟网段与 11010 端口。'
			]),

			E('div', { class: 'cbi-section' }, [
				E('h3', {}, ['运行状态与控制']),
				E('div', { class: 'table' }, [
					E('div', { class: 'tr' }, [
						E('div', { class: 'td left', style: 'width: 180px; font-weight: bold;' }, ['运行状态']),
						E('div', { class: 'td left' }, [E('strong', { id: 'et-running' }, ['-'])])
					]),
					E('div', { class: 'tr' }, [
						E('div', { class: 'td left', style: 'width: 180px; font-weight: bold;' }, ['开机自启']),
						E('div', { class: 'td left' }, [E('span', { id: 'et-enabled' }, ['-'])])
					]),
					E('div', { class: 'tr' }, [
						E('div', { class: 'td left', style: 'width: 180px; font-weight: bold;' }, ['核心版本']),
						E('div', { class: 'td left' }, [E('span', { id: 'et-version' }, ['-'])])
					]),
					E('div', { class: 'tr' }, [
						E('div', { class: 'td left', style: 'width: 180px; font-weight: bold;' }, ['配置文件']),
						E('div', { class: 'td left' }, [E('span', { id: 'et-config-state' }, ['-'])])
					])
				]),
				E('div', { style: 'margin-top: 12px; display: flex; flex-wrap: wrap; gap: 8px;' }, [
					E('button', {
						class: 'btn cbi-button cbi-button-positive',
						click: ui.createHandlerFn(this, function () { return self.runServiceOp('start'); })
					}, ['启动']),
					E('button', {
						class: 'btn cbi-button cbi-button-negative',
						click: ui.createHandlerFn(this, function () { return self.runServiceOp('stop'); })
					}, ['停止']),
					E('button', {
						class: 'btn cbi-button cbi-button-apply',
						click: ui.createHandlerFn(this, function () { return self.runServiceOp('restart'); })
					}, ['重启']),
					bootBtn
				])
			]),

			E('div', { id: 'et-runtime-box', class: 'cbi-section', style: st.running ? '' : 'display: none;' }, [
				E('h3', {}, ['节点与对等端（127.0.0.1:15888）']),
				E('p', { style: 'font-weight: bold; margin-bottom: 4px;' }, ['本机节点（easytier-cli node）']),
				E('pre', { id: 'et-node-info', style: 'overflow: auto; max-height: 220px; padding: 8px;' }, [st.node_info || '']),
				E('p', { style: 'font-weight: bold; margin: 8px 0 4px;' }, ['对等节点（easytier-cli peer）']),
				E('pre', { id: 'et-peer-info', style: 'overflow: auto; max-height: 260px; padding: 8px;' }, [st.peer_info || ''])
			]),

			E('div', { class: 'cbi-section' }, [
				E('h3', {}, ['编辑 /etc/easytier/config.toml']),
				textarea,
				E('div', { style: 'margin-top: 10px; display: flex; flex-wrap: wrap; gap: 8px;' }, [
					E('button', {
						class: 'btn cbi-button cbi-button-neutral',
						click: ui.createHandlerFn(this, function () {
							return callReadConfig(true).then(function (tpl) {
								if (tpl && tpl.exists) {
									textarea.value = tpl.content;
									ui.addNotification(null, E('p', '已载入路由器模板到编辑框（尚未保存），请替换 REPLACE_ME_* 后再保存。'), 'info');
								} else {
									ui.addNotification(null, E('p', '未找到 /etc/easytier/router.toml.example 模板文件。'), 'warning');
								}
							});
						})
					}, ['载入路由器模板']),
					E('button', {
						class: 'btn cbi-button cbi-button-save',
						click: ui.createHandlerFn(this, function () {
							return callWriteConfig(textarea.value).then(function (res) {
								ui.addNotification(null, E('p', (res && res.message) || '已保存'), (res && res.success) ? 'info' : 'warning');
								return callStatus().then(function (next) { self.updateStatusUI(next); });
							});
						})
					}, ['保存配置']),
					E('button', {
						class: 'btn cbi-button cbi-button-apply',
						click: ui.createHandlerFn(this, function () {
							return callWriteConfig(textarea.value).then(function (res) {
								if (!res || !res.success) {
									ui.addNotification(null, E('p', (res && res.message) || '保存失败'), 'warning');
									return;
								}
								return self.runServiceOp('restart');
							});
						})
					}, ['保存并重启'])
				])
			])
		]);

		setTimeout(function () {
			self.updateStatusUI(st);
		}, 0);

		poll.add(function () {
			return L.resolveDefault(callStatus(), null).then(function (next) {
				if (next) self.updateStatusUI(next);
			});
		}, 5);

		return viewEl;
	},

	handleSave: null,
	handleSaveApply: null,
	handleReset: null
});
