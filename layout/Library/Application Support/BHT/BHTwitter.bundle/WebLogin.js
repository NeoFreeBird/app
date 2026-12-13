// WebKit supplies uid from the active sign-in. Only return the public handle.
if (typeof uid !== "string" || !/^[1-9]\d{0,18}$/.test(uid) || (uid.length === 19 && uid > "9223372036854775807")) return null;
if (!/^https:\/\/(?:(?:www|mobile)\.)?(?:x|twitter)\.com$/.test(location.origin) || location.username || location.password) return null;
if (/^\/(?:i\/flow|account\/access|login|logout|signup)(?:\/|$)/.test(location.pathname) ||
    document.querySelector('input[type="password"], input[autocomplete="one-time-code"]')) return null;

const exact = id => id === uid || (Number.isSafeInteger(id) && String(id) === uid);
const valid = name => typeof name === "string" && /^[a-z0-9_]{1,15}$/i.test(name);
const read = fn => { try { return fn(); } catch { return null; } };
const names = new Map();
const add = name => { if (valid(name)) names.set(name.toLowerCase(), name); };
const environments = new Set();
let conflict = false;

function user(u, key) {
    if (!u) return;
    const ids = [key, u.userId, u.user_id, u.rest_id, u.id_str, u.userRef?.rest_id].filter(id => id != null);
    if (u.id_str == null && u.rest_id == null && /^\d+$/.test(u.id)) ids.push(u.id);
    if (!ids.length) return;
    if (!ids.every(exact)) { conflict = true; return; }
    [u.screenName, u.screen_name, u.core?.screen_name, u.userRef?.core?.screen_name, u.legacy?.screen_name].forEach(add);
}

function viewer(ctx) {
    if (!ctx || ctx.isLoggedIn === false) return;
    if (ctx.accountContext?.delegation) { conflict = true; return; }
    if (ctx.viewerId != null && !exact(ctx.viewerId)) { conflict = true; return; }
    if (exact(ctx.viewerId)) add(ctx.viewerScreenName);
    user(ctx.viewer, ctx.viewerId);
    if (ctx.relayEnvironment && ctx.isAuthenticated !== false) environments.add(ctx.relayEnvironment);
}

function accountState(state) {
    const session = state?.session;
    if (session?.user_id != null && !exact(session.user_id)) { conflict = true; return; }
    user(state?.entities?.users?.entities?.[uid], uid);
    user(session?.user, session?.user_id);
    viewer(session);
    viewer(state);
}

// X Web supplies viewerId and viewerScreenName at startup. After an in-page
// login its live React provider can be ready before the router or mobile menu.
read(() => viewer(window.__INITIAL_DATA__));
read(() => accountState(window.__INITIAL_STATE__));
const content = 'article,[role=article],aside,[data-testid="tweet"],[data-testid="UserCell"]';
const seen = new Set();
const stores = new Set();
function inspect(props) {
    if (!props || seen.has(props)) return;
    seen.add(props);
    const value = props.value;
    if (value?.environment?.getStore) environments.add(value.environment);
    if (value?.isLoggedIn === true) read(() => viewer(value));
    if (props.viewerId != null && props.viewer) read(() => viewer(props));
    const router = props.router ?? value?.router ?? value;
    if (typeof router?.navigate === "function") read(() => viewer(router.options?.context));
    const store = props.store ?? value?.store;
    if (typeof store?.getState === "function" && !stores.has(store)) {
        stores.add(store);
        read(() => accountState(store.getState()));
    }
}

// Walk only the ancestors of the app shell. React can leave an older fiber
// on a DOM node, so use the branch that belongs to the committed root.
for (const el of [document.querySelector("main"), document.querySelector('[role="main"]'),
                  document.querySelector("header"), document.querySelector("nav"),
                  document.querySelector('button[aria-label="Account menu" i]'),
                  document.querySelector("#react-root > *"), document.body, document]) {
    if (!el || el.closest?.(content)) continue;
    for (const key of Object.getOwnPropertyNames(el)) {
        if (key.startsWith("__reactProps$") && el.parentElement?.id === "react-root") {
            let props = el[key];
            for (let i = 0; props && i < 5; i++, props = props.children?.props) inspect(props);
        }
        if (!/^__react(?:Fiber|Container)\$/.test(key)) continue;
        const path = [];
        for (let node = el[key]; node && path.length < 160; node = node.return) path.push(node);
        const root = path[path.length - 1];
        const current = root?.stateNode?.current;
        if (!root || root.return) continue;
        if (current) inspect(current.memoizedProps);
        const alternate = current && current !== root && root.alternate === current;
        for (const node of path) inspect((alternate ? node.alternate : node)?.memoizedProps);
    }
}
// When the UI has only an avatar, look up exactly one user in the local Relay store.
if (!conflict && !names.size && allowLegacyProfile) {
    for (const environment of environments) read(() => {
        const source = environment.getStore().getSource();
        const record = source.get(btoa("User:" + uid));
        if (record?.__typename !== "User" || !exact(record.rest_id)) return;
        const core = record.core?.__ref ? source.get(record.core.__ref) : record.core;
        add(core?.screen_name);
    });
}
if (conflict || names.size > 1) return null;
if (names.size) return names.values().next().value;

// Fallback for older mobile pages with no viewer state. Only account controls
// are meaningful here. Never take a name from a post or a suggested user.
if (!allowLegacyProfile || document.querySelector('[role=dialog], [aria-modal=true]')) return null;
const visible = el => el.getClientRects().length && !el.closest('[hidden],[aria-hidden=true]') &&
    getComputedStyle(el).visibility === "visible" && getComputedStyle(el).opacity !== "0";
const route = path => {
    const name = /^\/([a-z0-9_]{1,15})\/?$/i.exec(path)?.[1];
    return name && !/^(i|home|explore|search|messages|notifications|settings|compose|login|logout|signup|account|accounts|intent|bookmarks|lists|connect|communities|premium|privacy|tos|help|share|download|profile|grok|jobs|chat|tabs|about|sessions|verified)$/i.test(name) ? name : null;
};
const inFeed = el => el.closest(content + ',[data-testid="cellInnerDiv"]');
for (const a of document.querySelectorAll('nav a[href],[role=navigation] a[href],a[data-testid$="_Profile_Link"],a[data-testid="AppTabBar_Profile_Link_Mobile"]')) {
    if (inFeed(a) || a.origin !== location.origin || a.username || a.password) continue;
    if (!/^(?:\/(?!\/)|https:\/\/)/i.test(a.getAttribute("href") || "")) continue;
    if (/^(?:AppTabBar_Profile_Link(?:_Mobile)?|SideNav_Profile_Link|AppDrawer_Profile_Link)$/.test(a.dataset.testid) ||
        /^profile$/i.test(a.getAttribute("aria-label") || a.textContent.trim())) add(route(a.pathname));
}
const account = '[data-testid="SideNav_AccountSwitcher_Button"],[data-testid="UserDrawerAccountSwitcher"],[data-testid="DashButton_ProfileIcon_Link"],header button[aria-label="Account menu" i],[role=banner] [role=button][aria-label="Account menu" i]';
for (const el of document.querySelectorAll(account)) {
    if (inFeed(el) || !visible(el) || el.closest('[role=menu]')) continue;
    for (const m of el.innerText.matchAll(/(?:^|\s)@([a-z0-9_]{1,15})(?=\s|$)/gi)) add(m[1]);
    for (const avatar of el.querySelectorAll('[data-testid^="UserAvatar-Container-"]')) {
        const h = avatar.dataset.testid.slice("UserAvatar-Container-".length);
        if (visible(avatar) && !inFeed(avatar) && !/^(unknown|undefined|null|default|self|user|\d+)$/i.test(h)) add(h);
    }
}
const profile = route(location.pathname);
if (profile) {
    for (const el of document.querySelectorAll('a[href*="/profile"],[data-testid="editProfileButton"],[data-testid="Profile_Edit_Button"],button,[role=button],[role=link]')) {
        if (el.closest(content + ',nav,[role=dialog],[role=navigation]') || !visible(el)) continue;
        if (el.matches("a[href]") && el.origin !== location.origin) continue;
        if (el.pathname === "/settings/profile" || el.matches('[data-testid="editProfileButton"],[data-testid="Profile_Edit_Button"]') ||
            [el.getAttribute("aria-label"), el.title, el.innerText].some(t => t && /^edit\s+(my\s+)?profile$/i.test(t.trim()))) add(profile);
    }
}
if (names.size) return names.size === 1 ? names.values().next().value : null;
// An already registered account can resume by ID on a loaded Home page.
return /^\/home\/?$/.test(location.pathname) && document.querySelector("main article") ? "" : null;
