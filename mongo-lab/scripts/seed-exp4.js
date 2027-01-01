db.getSiblingDB("admin").auth("lab_admin", process.env.LAB_ADMIN_PASS);
const crypto = require("crypto");
const shop = db.getSiblingDB("security_lab");
const hr = db.getSiblingDB("hr_payroll");
const hex = (n) => crypto.randomBytes(n).toString("hex");
const md5 = (s) => crypto.createHash("md5").update(s).digest("hex");

shop.users.find({}, { _id: 1 }).forEach(u =>
  shop.users.updateOne({ _id: u._id },
    { $set: { password: `test-pass-${u._id}` }, $unset: { reset_token: "", reset_token_sha256: "" } }));

[3, 7, 12].forEach(id => shop.users.updateOne({ _id: id }, { $set: { reset_token: hex(16) } }));

shop.api_tokens.drop();
shop.api_tokens.insertMany([
  { service: "payment-service",  token: `svc_${hex(20)}`, scope: "charge" },
  { service: "shipping-service", token: `svc_${hex(20)}`, scope: "labels" },
  { service: "report-service",   token: `svc_${hex(20)}`, scope: "read-all" },
]);

shop.legacy_accounts.drop();
shop.legacy_accounts.insertMany([
  ["k.weber", "Welcome1"], ["j.fischer", "Summer2026!"], ["m.bauer", "Summer2026!"],
  ["s.taylor", "qwerty123"], ["l.wilson", "Company#1"],
].map(([username, pw]) => ({ username, scheme: "md5", password_hash: md5(pw) })));

hr.employees.find({}, { _id: 1 }).forEach(e =>
  hr.employees.updateOne({ _id: e._id },
    { $set: { bank_account: `TEST-ACCT-${999 + e._id}` }, $unset: { bank_account_enc: "" } }));

printjson({
  plaintext_passwords: shop.users.countDocuments({ password: /^test-pass-/ }),
  plaintext_reset_tokens: shop.users.countDocuments({ reset_token: { $exists: true } }),
  plaintext_api_tokens: shop.api_tokens.countDocuments({ token: { $exists: true } }),
  md5_legacy_accounts: shop.legacy_accounts.countDocuments({ scheme: "md5" }),
  plaintext_bank_accounts: hr.employees.countDocuments({ bank_account: { $exists: true } }),
});
