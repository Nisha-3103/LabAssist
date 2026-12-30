const test=require("node:test"),assert=require("node:assert/strict");
const {
  initialTickets,
  summarize,
  countOpenHighPriority,
  filterTickets,
  createTicket,
  toggleStatus
} = require("../site/tickets.js");
test("six seed tickets: four open two resolved",()=>assert.deepEqual(summarize(initialTickets()),{total:6,open:4,resolved:2}));
test("seed copies are independent",()=>{const items=initialTickets();items[0].status="Resolved";assert.equal(initialTickets()[0].status,"Open");});
test("category plus case-insensitive search",()=>assert.deepEqual(filterTickets(initialTickets(),"Network"," wi-fi ").map(t=>t.id),["L103"]));
test("create adds new open ticket, unique id and preserves prior records",()=>{const seed=initialTickets();const updated=createTicket(seed,{title:"Mouse broken",location:"Lab B",category:"Computers",priority:"High"});assert.equal(seed.length,6);assert.equal(updated.at(-1).id,"L107");assert.deepEqual(summarize(updated),{total:7,open:5,resolved:2});});
test("reject blank or invalid ticket input",()=>assert.throws(()=>createTicket(initialTickets(),{title:" ",location:"Lab B",category:"Computers",priority:"High"})));
test("resolve then reopen restores original count",()=>{const updated=toggleStatus(initialTickets(),"L101");assert.deepEqual(summarize(updated),{total:6,open:3,resolved:3});assert.deepEqual(summarize(toggleStatus(updated,"L101")),{total:6,open:4,resolved:2});});
test("priority filter returns only high priority tickets", () => {
  const seed = initialTickets();

  const result = filterTickets(seed, "", "", "High");

  assert.equal(result.length, 3);
  assert.ok(result.every(ticket => ticket.priority === "High"));
});

test("open high priority count excludes resolved tickets", () => {
  const seed = initialTickets();

  assert.equal(countOpenHighPriority(seed), 2);
});

test("combined category search and priority filters work", () => {
  const seed = initialTickets();

  const result = filterTickets(seed, "Network", "Wi-Fi", "High");

  assert.equal(result.length, 1);
  assert.equal(result[0].id, "L103");
});

test("open high priority count updates after create resolve and reopen", () => {
  let tickets = initialTickets();

  assert.equal(countOpenHighPriority(tickets), 2);

  tickets = createTicket(tickets, {
    title: "Mouse broken",
    location: "Lab B",
    category: "Computers",
    priority: "High"
  });

  assert.equal(countOpenHighPriority(tickets), 3);

  const newTicket = tickets[tickets.length - 1];

  tickets = toggleStatus(tickets, newTicket.id);
  assert.equal(countOpenHighPriority(tickets), 2);

  tickets = toggleStatus(tickets, newTicket.id);
  assert.equal(countOpenHighPriority(tickets), 3);
});