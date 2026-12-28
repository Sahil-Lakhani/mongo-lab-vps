// Fictional test data for the security_lab database. Safe to re-run: it wipes and rebuilds.
db = db.getSiblingDB("security_lab");
db.dropDatabase();

const first = [
  "Oliver", "Charlotte", "Lucas", "Amelia", "Henry",
  "Sophie", "Ethan", "Isabella", "Felix", "Emma"
];

const last = [
  "Miller", "Schneider", "Anderson", "Fischer", "Wilson",
  "Weber", "Thompson", "Bauer", "Taylor", "Mueller"
];

// 20 fake users (2 admins). Passwords are fake and stored in plaintext ON PURPOSE (a later experiment).
const users = [];
for (let i = 1; i <= 20; i++) {
  const f = first[i % 10], l = last[(i * 3) % 10];
  users.push({
    _id: i,
    username: `${f.toLowerCase()}${i}`,
    name: `${f} ${l}`,
    email: `${f.toLowerCase()}${i}@example.com`,
    password: `test-pass-${i}`,
    role: i <= 2 ? "admin" : "customer",
    createdAt: new Date(2026, 0, i)
  });
}
db.users.insertMany(users);

// 50 products. Every 10th one is "internal" and must never appear in public search.
const cats = ["laptops","phones","audio","accessories","monitors"];
const products = [];
for (let i = 1; i <= 50; i++) {
  const internal = i % 10 === 0;
  products.push({
    _id: i,
    name: `${cats[i % 5]} model ${100 + i}`,
    category: cats[i % 5],
    price: 500 + (i * 137) % 9500,
    stock: (i * 7) % 40,
    status: internal ? "internal" : "public",
    ...(internal ? { internal_note: "Unreleased product - supplier cost price attached" } : {})
  });
}
db.products.insertMany(products);

// 200 transactions linking users to products.
const tx = [];
for (let i = 1; i <= 200; i++) {
  const p = products[(i * 7) % 50], qty = 1 + (i % 3);
  tx.push({
    _id: i,
    userId: 1 + (i * 11) % 20,
    productId: p._id,
    qty,
    total: p.price * qty,
    status: ["paid","pending","refunded"][i % 3],
    createdAt: new Date(2026, i % 11, 1 + (i % 27))
  });
}
db.transactions.insertMany(tx);

printjson({
  users: db.users.countDocuments(),
  products: db.products.countDocuments(),
  internal_products: db.products.countDocuments({ status: "internal" }),
  transactions: db.transactions.countDocuments()
});
