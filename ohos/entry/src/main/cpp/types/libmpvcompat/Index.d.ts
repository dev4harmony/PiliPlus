/**
 * libmpv 缺失符号兜底层的诊断接口。
 *
 * 正常设备上 missingSymbols() 返回空数组，且本库不会进入全局符号作用域
 * （globallyVisible() 为 false），libmpv 完全不会绑定到它。
 */
export const missingSymbols: () => string[];

/**
 * 本库是否已进入全局符号作用域。
 *
 * 仅在系统缺符号时才会被提升为 true —— 此时 libmpv 的未定义符号会解析到
 * 本库，由本库转发到系统真实实现或返回"能力不支持"。
 */
export const globallyVisible: () => boolean;
