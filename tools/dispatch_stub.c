/* 极简 libdispatch 桩：只给 Apple ld64 用，所有任务同步执行。
   ld64 用 dispatch 做并行解析/写文件，串行实现功能等价，只是慢一点。 */
#include <stdlib.h>
#include <string.h>

typedef void (^dispatch_block_t)(void);

struct dq { int dummy; };
struct dg { long count; };
struct ds { long value; };

void *dispatch_get_global_queue(long identifier, unsigned long flags) {
    static struct dq q; (void)identifier; (void)flags; return &q;
}
void *dispatch_get_main_queue(void) { static struct dq q; return &q; }
void *dispatch_queue_create(const char *label, void *attr) {
    static struct dq q; (void)label; (void)attr; return &q;
}
const char *dispatch_queue_get_label(void *q) { (void)q; return "stub"; }

void dispatch_sync(void *q, dispatch_block_t block) { (void)q; block(); }
void dispatch_sync_f(void *q, void *ctx, void (*fn)(void *)) { (void)q; fn(ctx); }
void dispatch_async(void *q, dispatch_block_t block) { (void)q; block(); }
void dispatch_async_f(void *q, void *ctx, void (*fn)(void *)) { (void)q; fn(ctx); }

void *dispatch_group_create(void) { return calloc(1, sizeof(struct dg)); }
void dispatch_group_enter(void *g) { ((struct dg *)g)->count++; }
void dispatch_group_leave(void *g) { ((struct dg *)g)->count--; }
long dispatch_group_wait(void *g, unsigned long long timeout) { (void)g; (void)timeout; return 0; }
void dispatch_group_notify(void *g, void *q, dispatch_block_t block) { (void)g; (void)q; block(); }

void dispatch_group_async(void *g, void *q, dispatch_block_t block) {
    (void)q; ((struct dg *)g)->count++; block(); ((struct dg *)g)->count--;
}
void dispatch_group_async_f(void *g, void *q, void *ctx, void (*fn)(void *)) {
    (void)q; ((struct dg *)g)->count++; fn(ctx); ((struct dg *)g)->count--;
}
void dispatch_activate(void *obj) { (void)obj; }
void *dispatch_queue_attr_make_with_qos_class(void *attr, int qos, int rel) {
    (void)attr; (void)qos; (void)rel; return NULL;
}

void dispatch_apply(size_t iterations, void *q, void (^block)(size_t)) {
    (void)q;
    for (size_t i = 0; i < iterations; i++) block(i);
}
void dispatch_apply_f(size_t iterations, void *q, void *ctx, void (*fn)(void *, size_t)) {
    (void)q;
    for (size_t i = 0; i < iterations; i++) fn(ctx, i);
}

void *dispatch_semaphore_create(long value) {
    struct ds *s = calloc(1, sizeof(struct ds)); s->value = value; return s;
}
long dispatch_semaphore_signal(void *s) { (void)s; return 0; }
long dispatch_semaphore_wait(void *s, unsigned long long timeout) { (void)s; (void)timeout; return 0; }

void dispatch_once_f(void *predicate, void *context, void (*function)(void *)) {
    long *p = (long *)predicate;
    if (*p == 0) { *p = 1; function(context); }
}

/* autoconf 要检查 -ldispatch 里有没有 dispatch_once 这个符号，
   所以除了宏之外再导出一个同名函数。 */
void dispatch_once(void *predicate, dispatch_block_t block) {
    dispatch_once_f(predicate, NULL, (void (*)(void *))block);
}

void dispatch_release(void *obj) { (void)obj; }
void dispatch_retain(void *obj) { (void)obj; }

void dispatch_after(unsigned long long when, void *q, dispatch_block_t block) {
    (void)when; (void)q; block();
}
