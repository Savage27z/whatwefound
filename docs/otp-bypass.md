# OTP and second-factor bypass: the shapes that actually pay

One-time codes are the most common authentication control on the internet and the one most often
reduced to a suggestion. The corpus already carries the classes (`web.otp-bypass`); this page is the
working checklist — what to send, what "broken" looks like, and how to tell a real break from a
cosmetic one.

## The one question that predicts the bug

**Who decides that the code was correct?** Every bypass below is an answer to that question.

| If the decision is… | The bug is | Test |
| --- | --- | --- |
| in the client (a flag, a redirect, a hidden field) | response manipulation | tamper the response and see whether the app advances |
| in the server, but on a value the client supplies | status/parameter tampering | flip `verified:false`, `otp_status`, `step`, `challenge:null` |
| in the server, against a stored code, with no attempt counter | brute force | 1,000 tries at 10–20 rps; 4-digit codes fall in minutes |
| in the server, with a counter keyed on the wrong dimension | limiter bypass | rotate the dimension the counter uses: IP, phone format, spacing, case, unicode digits, `+234` vs `0` |
| in the server, against a code that never expires and is never consumed | replay | verify once, then verify the same code again after use, after login, after password reset |
| in the server, but the code is returned somewhere the client can read | leak | check every response body, header, SMS-gateway callback, debug endpoint and WebSocket frame |

## The eight shapes, with the request that proves each

1. **Second factor as the only factor.** The verify handler resolves the account from a body field and
   never requires the password step. Send `{user_id, code}` with no session and see whether a session
   comes back. This is what paid on a trading platform (`pattern-otp-verify-second-factor-sole-credential`).
2. **Response tampering.** Proxy the verify call, change `{"verified":false}` to `true`, or the status
   from 401 to 200, and watch whether the client — or worse, a downstream server — believes it.
3. **Code reuse after consumption.** Verify, then verify the identical code again in a new session, in
   the password-reset flow, and on a second account. A code that is valid for "the next challenge"
   rather than "this challenge" is a permanent backdoor once one code leaks.
4. **No attempt counter, or a counter on the wrong key.** Count attempts per account, not per IP;
   per phone number normalised, not per string; and include the resend endpoint, which usually has its
   own limiter and none on failures.
5. **Prefix / partial comparison.** Some validators leak correctness one character at a time — a 401
   that comes back faster or with a different message for a correct prefix collapses 10^6 to 10*digits.
   Measure response time and body differences for correct-prefix vs wrong-prefix inputs.
6. **Race / TOCTOU.** Send the same correct code in two concurrent requests: two sessions, two coupon
   grants, two withdrawals. One-time means atomic single-use, not "checked then unset".
7. **Client-chosen target.** Verify accepts the destination (`phone`, `email`, `user_id`) in the body,
   and honours it — so a code sent to the attacker's own number authenticates the victim's account, or
   the reset flow writes a new factor onto someone else's account.
8. **Leak in transport.** The code appears in the API response (dev builds, verbose errors), in a
   redirect URL, in a log viewer, in an SMS-gateway status callback, in a WebSocket frame, or in a
   support ticket — the last one is how a $90k agent-redaction bypass was paid (`ai-2026-11-muse-otp-redaction-bypass`).

9. **Registration state desync — the bypass happens before the OTP step is reachable.** A registration
   submitted with invalid field values (HTML tags in `first_name`, special characters) is *refused* but the
   account row is partially persisted; the same email then reports "already registered". Resubmitting with
   valid values creates the account, and the login flow **never asks for the OTP** because the verification
   state was initialised on the first, failed attempt. The code was introduced by a write that is not
   wrapped in a transaction with the validation that follows it. Test: submit a registration that fails
   validation, then a valid one with the same email, then log in and look for the OTP prompt. Then repeat
   with the order reversed. The control is a clean registration, which does prompt. Watch for the same
   shape on password reset (request → invalid token → new request) and on email change.

## Anti-patterns that look like bugs and are not

- A 200 with an empty body for an unknown account is enumeration hygiene, not a bypass.
- A generic "invalid code" for expired codes is correct behaviour, not a missing state.
- A limiter that returns `429` after N attempts *per account* is the control working; record the number
  and move on. Do not hammer it to prove it exists.
- Client-side "resend in 30s" while the server accepts immediate resends is a real finding only if the
  resend resets the attempt counter or mints a new code without invalidating the previous one.

## What to capture for the report

For each shape: the exact request, the exact response, and a **control** — the same request with a
wrong code showing the refusal. Without the control, "it accepted my code" is indistinguishable from
"the endpoint accepts everything". That distinction is what makes the difference between a paid
finding and a thank-you note.
