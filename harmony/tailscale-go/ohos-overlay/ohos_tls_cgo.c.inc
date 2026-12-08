
#include <pthread.h>

static pthread_key_t _cgo_ohos_g_key;
static volatile int _cgo_ohos_g_key_ready = 0;
static pthread_once_t _cgo_ohos_g_once = PTHREAD_ONCE_INIT;

static void
_cgo_ohos_g_init(void) {
	if (pthread_key_create(&_cgo_ohos_g_key, NULL) == 0) {
		_cgo_ohos_g_key_ready = 1;
	}
}

__attribute__((constructor(101)))
static void
_cgo_ohos_g_ctor(void) {
	pthread_once(&_cgo_ohos_g_once, _cgo_ohos_g_init);
}

void*
_cgo_ohos_get_g(void) {
	if (!_cgo_ohos_g_key_ready) {
		return NULL;
	}
	return pthread_getspecific(_cgo_ohos_g_key);
}

void
_cgo_ohos_set_g(void* g) {
	if (!_cgo_ohos_g_key_ready) {
		pthread_once(&_cgo_ohos_g_once, _cgo_ohos_g_init);
	}
	if (_cgo_ohos_g_key_ready) {
		pthread_setspecific(_cgo_ohos_g_key, g);
	}
}
