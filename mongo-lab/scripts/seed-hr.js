// Experiment 3: a SECOND database on the same MongoDB server that the shop app never needs.
// It shows how far one app bug reaches when the app's database login is too powerful.
// All data is fictional. Safe to re-run: it wipes and rebuilds hr_payroll only.
const hr = db.getSiblingDB("hr_payroll");
hr.dropDatabase();

const names = ["Mia Becker","Noah Klein","Lena Wolf","Paul Neumann","Hannah Braun",
               "Jonas Hoffmann","Lea Schulz","Elias Koch","Clara Richter","Ben Zimmermann",
               "Marie Hartmann","Finn Krause","Lina Lange","Leon Schmitt","Emilia Meier"];
const depts = ["Engineering","Sales","Finance","Support","Marketing"];

hr.employees.insertMany(names.map((n, i) => ({
  _id: i + 1,
  name: n,
  department: depts[i % 5],
  salary_eur: 42000 + ((i * 3719) % 38000),
  bank_account: `TEST-ACCT-${String(1000 + i)}`,          // fake placeholder, not a real IBAN
  performance_note: i % 4 === 0 ? "Under review - confidential" : "Meets expectations",
})));

printjson({ hr_payroll_employees: hr.employees.countDocuments() });
