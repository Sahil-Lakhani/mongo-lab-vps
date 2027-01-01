const admin = db.getSiblingDB("admin");

function recreateUser(user, pwd, roles) {
  if (!pwd) throw new Error(`password for ${user} is empty - is .env loaded?`);
  if (admin.getUser(user)) admin.dropUser(user);
  admin.createUser({ user, pwd, roles });
}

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
