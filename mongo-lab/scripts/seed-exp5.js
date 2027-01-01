db.getSiblingDB("admin").auth("lab_admin", process.env.LAB_ADMIN_PASS);
const shop = db.getSiblingDB("security_lab");
const admin = db.getSiblingDB("admin");

admin.grantPrivilegesToRole("shopApp", [
  { resource: { db: "security_lab", collection: "orders" }, actions: ["find"] },
]);

const N = 300000, CUSTOMERS = 5000, BATCH = 5000;
const pad = (n) => String(n).padStart(5, "0");
const start = new Date("2025-01-01").getTime();
shop.orders.drop();
for (let b = 0; b < N; b += BATCH) {
  const docs = [];
  for (let i = b; i < b + BATCH; i++) {
    docs.push({
      _id: i + 1,
      order_no: `ORD-${String(i + 1).padStart(7, "0")}`,
      customer: `cust${pad((i * 7919) % CUSTOMERS)}`,
      created_at: new Date(start + ((i * 104729) % 31536000) * 1000),
      status: ["paid", "shipped", "delivered", "returned"][i % 4],
      total_eur: Math.round(((i * 37) % 50000) + 99) / 100,
      ship_to: `Teststrasse ${i % 200}, 10${pad(i % 1000).slice(2)} Musterstadt`,
    });
  }
  shop.orders.insertMany(docs, { ordered: false });
}

printjson({
  orders: shop.orders.countDocuments(),
  customers: shop.orders.distinct("customer").length,
  indexes: shop.orders.getIndexes().map(i => i.name),
  size_mb: Math.round(shop.orders.stats().size / 1048576),
});
