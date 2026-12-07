/* 桩版 dispatch 头文件，只满足 cctools/ld64 的编译需求 */
#ifndef DISPATCH_STUB_H
#define DISPATCH_STUB_H

#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef void *dispatch_queue_t;
typedef void *dispatch_queue_global_t;
typedef void *dispatch_queue_attr_t;
typedef void *dispatch_group_t;
typedef void *dispatch_semaphore_t;
typedef void *dispatch_once_t;
typedef void (^dispatch_block_t)(void);

#define DISPATCH_TIME_NOW 0ULL
#define DISPATCH_APPLY_AUTO ((dispatch_queue_t)-1)
#define DISPATCH_QUEUE_SERIAL NULL
#define DISPATCH_QUEUE_CONCURRENT ((void *)-1)
#define DISPATCH_TIME_FOREVER (~0ULL)
#define DISPATCH_QUEUE_PRIORITY_DEFAULT 0
#define DISPATCH_QUEUE_PRIORITY_HIGH 2
#define DISPATCH_QUEUE_PRIORITY_LOW (-2)
#define DISPATCH_QUEUE_PRIORITY_BACKGROUND (-32768)
#define QOS_CLASS_DEFAULT 0
#define QOS_CLASS_USER_INITIATED 1
#define QOS_CLASS_UTILITY (-1)
#define QOS_CLASS_BACKGROUND (-2)

dispatch_queue_t dispatch_get_global_queue(long identifier, unsigned long flags);
dispatch_queue_t dispatch_get_main_queue(void);
dispatch_queue_t dispatch_queue_create(const char *label, void *attr);
const char *dispatch_queue_get_label(dispatch_queue_t q);

void dispatch_sync(dispatch_queue_t q, dispatch_block_t block);
void dispatch_sync_f(dispatch_queue_t q, void *ctx, void (*fn)(void *));
void dispatch_async(dispatch_queue_t q, dispatch_block_t block);
void dispatch_async_f(dispatch_queue_t q, void *ctx, void (*fn)(void *));

dispatch_group_t dispatch_group_create(void);
void dispatch_group_enter(dispatch_group_t g);
void dispatch_group_leave(dispatch_group_t g);
long dispatch_group_wait(dispatch_group_t g, unsigned long long timeout);
void dispatch_group_notify(dispatch_group_t g, dispatch_queue_t q, dispatch_block_t block);
void dispatch_group_async(dispatch_group_t g, dispatch_queue_t q, dispatch_block_t block);
void dispatch_group_async_f(dispatch_group_t g, dispatch_queue_t q, void *ctx, void (*fn)(void *));
void dispatch_activate(void *obj);
dispatch_queue_attr_t dispatch_queue_attr_make_with_qos_class(dispatch_queue_attr_t attr, int qos, int rel);

void dispatch_apply(size_t iterations, dispatch_queue_t q, void (^block)(size_t));
void dispatch_apply_f(size_t iterations, dispatch_queue_t q, void *ctx, void (*fn)(void *, size_t));

dispatch_semaphore_t dispatch_semaphore_create(long value);
long dispatch_semaphore_signal(dispatch_semaphore_t s);
long dispatch_semaphore_wait(dispatch_semaphore_t s, unsigned long long timeout);

void dispatch_once_f(void *predicate, void *context, void (*function)(void *));
void dispatch_release(void *obj);
void dispatch_retain(void *obj);
void dispatch_after(unsigned long long when, dispatch_queue_t q, dispatch_block_t block);

#define dispatch_once(predicate, block) \
    dispatch_once_f((void *)(predicate), NULL, (void (*)(void *))(block))

#ifdef __cplusplus
}
#endif

#endif
