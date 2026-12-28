// Experiment 3: database users. Passwords come from environment variables (from .env), never from this file.
//   lab_admin     - role root. For YOU (setup, seeding). Never used by the app.
//   app_overpriv  - role root. THE MISTAKE: the app logs in as an all-powerful user.
//   app_least     - custom role shopApp: read-only on the 3 shop collections. THE FIX.
// Safe to re-run: existing users/role are dropped and recreated.
const admin = db.getSiblingDB("admin");

function recreateUser(user, pwd, roles) {
  if (!pwd) throw new Error(`password for ${user} is empty - is .env loaded?`);
  if (admin.getUser(user)) admin.dropUser(user);
  admin.createUser({ user, pwd, roles });
}

// Least-privilege role: only "find" (read), only on the collections the shop app really uses.
if (admin.getRole("shopApp")) admin.dropRole("shopApp");
admin.createRole({
  role: "shopApp",
  privileges: [
    { resource: { db: "security_lab", collection: "products" },     actions: ["find"] },
    { resource: { db: "security_lab", collection: "users" },        actions: ["find"] },
    { resource: { db: "security_lab", collection: "transactions" }, actions: ["find"] },
  ],
  roles: [],
});

recreateUser("lab_admin",    process.env.LAB_ADMIN_PASS, ["root"]);
recreateUser("app_overpriv", process.env.OVERPRIV_PASS,  ["root"]);
recreateUser("app_least",    process.env.LEAST_PASS,     [{ role: "shopApp", db: "admin" }]);

printjson(admin.getUsers().users.map(u => ({ user: u.user, roles: u.roles.map(r => r.role) })));
