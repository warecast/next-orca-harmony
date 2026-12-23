import { expect, it } from 'vitest'
import {
  containsSecretLike,
  redactSecretLike,
  sanitizeCrashReportString
} from './crash-report-redaction'

it('redacts env-style secret assignments whose key word has a prefix', () => {
  expect(
    redactSecretLike(
      'NOTION_TOKEN=ntn_abc123 MY_API_KEY=k1 DB_PASSWORD=p AWS_SECRET_ACCESS_KEY=s private_key: pk access-key=ak'
    )
  ).toBe(
    'NOTION_TOKEN=[redacted] MY_API_KEY=[redacted] DB_PASSWORD=[redacted] AWS_SECRET_ACCESS_KEY=[redacted] private_key=[redacted] access-key=[redacted]'
  )
})

it('leaves prose and non-secret assignments alone', () => {
  const text =
    'max_tokens=4096 used; MY_TOKEN_COUNT is 3; sort_key=name; mytoken=abc; the secret is out'
  expect(redactSecretLike(text)).toBe(text)
})

it('redacts Slack xoxe- refresh tokens', () => {
  expect(redactSecretLike('refresh xoxe-1-made-up-example-token')).toBe('refresh [redacted-secret]')
})

it('redacts a whole private key that follows a secret key name', () => {
  const key =
    '-----BEGIN RSA PRIVATE KEY-----\nmade-up-body\nmade-up-end\n-----END RSA PRIVATE KEY-----'
  const text = `private_key: ${key}\nDEPLOY_SECRET="${key}"\nnext line`
  const redacted = 'private_key=[redacted]\nDEPLOY_SECRET=[redacted]\nnext line'
  expect(redactSecretLike(text)).toBe(redacted)
  expect(sanitizeCrashReportString(text)).toBe(redacted)
})

it('redacts a whole PGP private key block, alone or after a secret key name', () => {
  const key =
    '-----BEGIN PGP PRIVATE KEY BLOCK-----\n\nmade-up-body\n-----END PGP PRIVATE KEY BLOCK-----'
  const text = `${key}\nprivate_key: ${key}\nnext line`
  const redacted = '[redacted-secret]\nprivate_key=[redacted]\nnext line'
  expect(containsSecretLike(key)).toBe(true)
  expect(redactSecretLike(text)).toBe(redacted)
  expect(sanitizeCrashReportString(text)).toBe(redacted)
})

it('redacts to the end after a private key left open inside a PGP block', () => {
  const text =
    '-----BEGIN PGP PRIVATE KEY BLOCK-----\n-----BEGIN RSA PRIVATE KEY-----\n-----END PGP PRIVATE KEY BLOCK-----\nmade-up-body'
  expect(redactSecretLike(text)).toBe('[redacted-secret]')
  expect(sanitizeCrashReportString(text)).toBe('[redacted-secret]')
})
