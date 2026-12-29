# Changelog

## 0.1.0

Initial version of the normalization, comparison, parsing and provider
range helpers. Compatibility targets [T3 revision 7434e4a](https://github.com/smithersai/t3code/blob/7434e4a745eb8b909aee6764d48bc51d79f9451e/packages/shared/src/semver.ts).
Test with both the current and candidate implementations before using a
result for update eligibility. Roll back by removing the caller's import
and dependency. The implementation stores no state.
