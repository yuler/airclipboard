//go:build darwin

// The Master Secret lives in the login (file-based) Keychain as a generic
// password. Security.framework is called directly instead of shelling out to
// /usr/bin/security, whose ACL would trust the security tool and so any
// process. The data-protection keychain would need a provisioning profile.

package config

/*
#cgo LDFLAGS: -framework Security -framework CoreFoundation
#include <CoreFoundation/CoreFoundation.h>
#include <Security/Security.h>
#include <stdlib.h>
#include <string.h>

static CFStringRef acStr(const char *s) {
	return CFStringCreateWithCString(NULL, s, kCFStringEncodingUTF8);
}

// acQuery returns a mutable generic-password query for service/account.
static CFMutableDictionaryRef acQuery(const char *service, const char *account) {
	CFMutableDictionaryRef q = CFDictionaryCreateMutable(NULL, 0,
		&kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
	CFStringRef svc = acStr(service);
	CFStringRef acc = acStr(account);
	CFDictionarySetValue(q, kSecClass, kSecClassGenericPassword);
	CFDictionarySetValue(q, kSecAttrService, svc);
	CFDictionarySetValue(q, kSecAttrAccount, acc);
	CFRelease(svc);
	CFRelease(acc);
	return q;
}

static OSStatus acKcSet(const char *service, const char *account, const char *secret, size_t len) {
	CFMutableDictionaryRef q = acQuery(service, account);
	CFDataRef data = CFDataCreate(NULL, (const UInt8 *)secret, (CFIndex)len);
	CFMutableDictionaryRef attrs = CFDictionaryCreateMutable(NULL, 0,
		&kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
	CFDictionarySetValue(attrs, kSecValueData, data);
	OSStatus st = SecItemUpdate(q, attrs);
	if (st == errSecItemNotFound) {
		CFStringRef label = acStr("AirClipboard Master Secret");
		CFDictionarySetValue(q, kSecAttrLabel, label);
		CFDictionarySetValue(q, kSecValueData, data);
		st = SecItemAdd(q, NULL);
		CFRelease(label);
	}
	CFRelease(attrs);
	CFRelease(data);
	CFRelease(q);
	return st;
}

// On success *out is a malloc'd copy of *outLen bytes.
static OSStatus acKcGet(const char *service, const char *account, char **out, size_t *outLen) {
	*out = NULL;
	*outLen = 0;
	CFMutableDictionaryRef q = acQuery(service, account);
	CFDictionarySetValue(q, kSecReturnData, kCFBooleanTrue);
	CFDictionarySetValue(q, kSecMatchLimit, kSecMatchLimitOne);
	CFTypeRef result = NULL;
	OSStatus st = SecItemCopyMatching(q, &result);
	CFRelease(q);
	if (st != errSecSuccess) return st;
	if (result == NULL || CFGetTypeID(result) != CFDataGetTypeID()) {
		if (result != NULL) CFRelease(result);
		return errSecDecode;
	}
	CFIndex n = CFDataGetLength((CFDataRef)result);
	*out = malloc((size_t)n + 1);
	if (*out == NULL) {
		CFRelease(result);
		return errSecAllocate;
	}
	memcpy(*out, CFDataGetBytePtr((CFDataRef)result), (size_t)n);
	*outLen = (size_t)n;
	CFRelease(result);
	return errSecSuccess;
}

static OSStatus acKcDelete(const char *service, const char *account) {
	CFMutableDictionaryRef q = acQuery(service, account);
	OSStatus st = SecItemDelete(q);
	CFRelease(q);
	return st;
}

// acKcMessage returns a malloc'd UTF-8 description of st, or NULL.
static char *acKcMessage(OSStatus st) {
	CFStringRef msg = SecCopyErrorMessageString(st, NULL);
	if (msg == NULL) return NULL;
	CFIndex max = CFStringGetMaximumSizeForEncoding(CFStringGetLength(msg), kCFStringEncodingUTF8) + 1;
	char *buf = malloc((size_t)max);
	if (buf != NULL && !CFStringGetCString(msg, buf, max, kCFStringEncodingUTF8)) {
		free(buf);
		buf = NULL;
	}
	CFRelease(msg);
	return buf;
}
*/
import "C"

import (
	"fmt"
	"unsafe"
)

type keychainStore struct {
	service string
}

func newPlatformKeychain() SecretStore {
	return &keychainStore{service: KeychainService}
}

func keychainError(op string, st C.OSStatus) error {
	if st == C.errSecItemNotFound {
		return ErrSecretNotFound
	}
	msg := "unknown error"
	if m := C.acKcMessage(st); m != nil {
		msg = C.GoString(m)
		C.free(unsafe.Pointer(m))
	}
	return fmt.Errorf("keychain %s: %s (OSStatus %d)", op, msg, int(st))
}

func (k *keychainStore) cStrings(account string) (svc, acc *C.char, free func()) {
	svc = C.CString(k.service)
	acc = C.CString(account)
	return svc, acc, func() {
		C.free(unsafe.Pointer(svc))
		C.free(unsafe.Pointer(acc))
	}
}

func (k *keychainStore) Get(account string) (string, error) {
	svc, acc, free := k.cStrings(account)
	defer free()
	var out *C.char
	var outLen C.size_t
	if st := C.acKcGet(svc, acc, &out, &outLen); st != C.errSecSuccess {
		return "", keychainError("read", st)
	}
	defer C.free(unsafe.Pointer(out))
	return C.GoStringN(out, C.int(outLen)), nil
}

func (k *keychainStore) Set(account, secret string) error {
	svc, acc, free := k.cStrings(account)
	defer free()
	s := C.CString(secret)
	defer C.free(unsafe.Pointer(s))
	if st := C.acKcSet(svc, acc, s, C.size_t(len(secret))); st != C.errSecSuccess {
		return keychainError("write", st)
	}
	return nil
}

func (k *keychainStore) Delete(account string) error {
	svc, acc, free := k.cStrings(account)
	defer free()
	if st := C.acKcDelete(svc, acc); st != C.errSecSuccess {
		return keychainError("delete", st)
	}
	return nil
}
