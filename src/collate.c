// Keep ICU's versioned symbol names out of the portable Zig module.
#include <unicode/ucol.h>

int compare_en_us(const char *a, int32_t a_len, const char *b, int32_t b_len) {
    UErrorCode status = U_ZERO_ERROR;
    UCollator *collator = ucol_open("en_US", &status);
    if (U_FAILURE(status)) return 2;
    UCollationResult result = ucol_strcollUTF8(collator, a, a_len, b, b_len, &status);
    ucol_close(collator);
    return U_FAILURE(status) ? 2 : result;
}
