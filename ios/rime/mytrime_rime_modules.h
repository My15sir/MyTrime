/* SPDX-FileCopyrightText: 2026 MyTrime contributors
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

#ifndef MYTRIME_RIME_MODULES_H_
#define MYTRIME_RIME_MODULES_H_

#ifdef __cplusplus
extern "C" {
#endif

/*! 显式引用 lua / octagram / predict 三个合并插件的模块注册 TU，
 *  防止静态链接时被裁剪。必须在 rime_api->setup() 之前调用一次。
 *  幂等：重复调用无副作用。 */
void mytrime_rime_require_modules(void);

#ifdef __cplusplus
}
#endif

#endif /* MYTRIME_RIME_MODULES_H_ */
