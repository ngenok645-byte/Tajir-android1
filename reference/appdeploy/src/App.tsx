import { useEffect, useMemo, useState } from 'react';
import { api, image } from '@appdeploy/client';
import {
  Sprout,
  Tractor,
  Store,
  Wheat,
  FlaskConical,
  ShieldCheck,
  MessageCircle,
  Menu,
  Search,
  Bell,
  Plus,
  ArrowUpRight,
  MapPin,
  CalendarDays,
  Camera,
  ChevronRight,
  Package,
  ClipboardList,
  Wallet,
  Users,
  Leaf,
  X,
  CheckCircle2,
  CircleHelp,
} from 'lucide-react';

type Tab =
  | 'Overview'
  | 'Marketplace'
  | 'Tractor Services'
  | 'Farm Management'
  | 'Harvest'
  | 'Research & Advisory'
  | 'Risk & Insurance'
  | 'Farm AI'
  | 'Messages'
  | 'Accounts & Branches';
type Product = {
  name: string;
  category: string;
  price: number;
  unit: string;
  seller: string;
  stock: string;
};
type Job = {
  service: string;
  location: string;
  acres: number;
  date: string;
  status: string;
};
const initialProducts: Product[] = [
  {
    name: 'Dry maize',
    category: 'Cereals',
    price: 3200,
    unit: '90 kg bag',
    seller: 'TAJIR Narok Store',
    stock: 'Available',
  },
  {
    name: 'Certified bean seed',
    category: 'Seeds',
    price: 185,
    unit: 'kg',
    seller: 'Approved supplier',
    stock: 'Available',
  },
  {
    name: 'DAP fertilizer',
    category: 'Fertilizers',
    price: 3950,
    unit: '50 kg bag',
    seller: 'TAJIR Partner Branch',
    stock: 'Ask seller',
  },
];
const initialJobs: Job[] = [
  {
    service: 'Ploughing',
    location: 'Ntulelei, Narok',
    acres: 3,
    date: '22 Dec 2026',
    status: 'Awaiting owner',
  },
  {
    service: 'Harrowing',
    location: 'Ololulunga, Narok',
    acres: 2,
    date: '24 Dec 2026',
    status: 'Matched',
  },
];
const tabs: { name: Tab; icon: typeof Sprout; group: string }[] = [
  { name: 'Overview', icon: Sprout, group: 'Home' },
  { name: 'Marketplace', icon: Store, group: 'Trade' },
  { name: 'Tractor Services', icon: Tractor, group: 'Services' },
  { name: 'Farm Management', icon: ClipboardList, group: 'Harvest' },
  { name: 'Harvest', icon: Wheat, group: 'Harvest' },
  { name: 'Research & Advisory', icon: FlaskConical, group: 'Harvest' },
  { name: 'Risk & Insurance', icon: ShieldCheck, group: 'Harvest' },
  { name: 'Farm AI', icon: CircleHelp, group: 'Harvest' },
  { name: 'Messages', icon: MessageCircle, group: 'Connect' },
  { name: 'Accounts & Branches', icon: Users, group: 'Manage' },
];

function App() {
  const [active, setActive] = useState<Tab>('Overview');
  const [products, setProducts] = useState(initialProducts);
  const [jobs, setJobs] = useState(initialJobs);
  const [role, setRole] = useState('Client / Farmer');
  const [showProduct, setShowProduct] = useState(false);
  const [showJob, setShowJob] = useState(false);
  const [productName, setProductName] = useState('');
  const [productPrice, setProductPrice] = useState('');
  const [jobService, setJobService] = useState('Ploughing');
  const [jobAcres, setJobAcres] = useState('1');
  const [notice, setNotice] = useState('');
  const [search, setSearch] = useState('');
  const [currentAccount, setCurrentAccount] = useState<{ fullName: string; phone: string; role: string } | null>(null);
  const [logoFailed, setLogoFailed] = useState(false);
  const [authMode, setAuthMode] = useState<'login' | 'register'>('login');
  const [authPhone, setAuthPhone] = useState('');
  const [authPin, setAuthPin] = useState('');
  const [authName, setAuthName] = useState('');
  const [authNationalId, setAuthNationalId] = useState('');
  const [authRole, setAuthRole] = useState('Client / Farmer');
  const [authLoading, setAuthLoading] = useState(false);
  const [authMessage, setAuthMessage] = useState('');
  const [farmQuestion, setFarmQuestion] = useState('');
  const [farmChat, setFarmChat] = useState<{ role: 'user' | 'assistant'; content: string }[]>([]);
  const [farmAiLoading, setFarmAiLoading] = useState(false);
  const [receiptLoading, setReceiptLoading] = useState(false);
  const [receiptResult, setReceiptResult] = useState('');
  const filteredProducts = useMemo(
    () =>
      products.filter(p => p.name.toLowerCase().includes(search.toLowerCase())),
    [products, search]
  );
  const addProduct = () => {
    if (!productName.trim() || Number(productPrice) <= 0) {
      setNotice('Enter a product name and a valid price.');
      return;
    }
    setProducts([
      {
        name: productName.trim(),
        category: 'Other',
        price: Number(productPrice),
        unit: 'unit',
        seller: role,
        stock: 'Ask seller',
      },
      ...products,
    ]);
    setProductName('');
    setProductPrice('');
    setShowProduct(false);
    setNotice('Product listing added to this preview.');
  };
  const addJob = () => {
    if (Number(jobAcres) <= 0) {
      setNotice('Enter acreage greater than zero.');
      return;
    }
    setJobs([
      {
        service: jobService,
        location: 'Your selected area',
        acres: Number(jobAcres),
        date: 'Date to confirm',
        status: 'New request',
      },
      ...jobs,
    ]);
    setShowJob(false);
    setNotice('Service request added to this preview.');
  };
  const money = (n: number) => 'KSh ' + n.toLocaleString('en-KE');
  const submitAuth = async (event: React.FormEvent) => {
    event.preventDefault();
    setAuthLoading(true);
    setAuthMessage('');
    try {
      const enteredPhone = authPhone.trim();
      const phoneDigits = enteredPhone.replace(/\D/g, '');
      const normalizedPhone = phoneDigits.startsWith('0')
        ? '+254' + phoneDigits.slice(1)
        : phoneDigits.startsWith('254')
          ? '+' + phoneDigits
          : phoneDigits.length === 9
            ? '+254' + phoneDigits
            : enteredPhone;
      const payload = authMode === 'login'
        ? { phone: normalizedPhone, pin: authPin }
        : { fullName: authName.trim(), nationalId: authNationalId.trim(), phone: normalizedPhone, pin: authPin, role: authRole };
      const result = await api.post(authMode === 'login' ? '/api/auth/login' : '/api/auth/register', payload);
      setCurrentAccount(result.data.account);
      setRole(result.data.account.role);
      setAuthPin('');
      setAuthMessage(authMode === 'login' ? 'You are now signed in.' : 'Your account has been created and you are signed in.');
    } catch (err) {
      const response = (err as { response?: { data?: { error?: string; message?: string } } }).response;
      setAuthMessage(response?.data?.error || response?.data?.message || 'We could not complete sign-in. Check your number and PIN, then try again.');
    } finally {
      setAuthLoading(false);
    }
  };
  const askFarmAi = async (event: React.FormEvent) => {
    event.preventDefault();
    const question = farmQuestion.trim();
    if (question.length < 5 || farmAiLoading) return;
    const history = farmChat;
    setFarmChat([...history, { role: 'user', content: question }]);
    setFarmQuestion('');
    setFarmAiLoading(true);
    try {
      const response = await api.post('/api/farm-ai/ask', { question, history });
      setFarmChat(current => [...current, { role: 'assistant', content: response.data.answer || 'I could not prepare an answer. Please try again.' }]);
    } catch (err) {
      const message = (err as { response?: { data?: { error?: string } } }).response?.data?.error || 'Farm AI is temporarily unavailable. Please try again.';
      setFarmChat(current => [...current, { role: 'assistant', content: message }]);
    } finally { setFarmAiLoading(false); }
  };
  const readFarmReceipt = async (file?: File) => {
    if (!file) return;
    if (!['image/jpeg', 'image/png', 'image/webp'].includes(file.type)) { setReceiptResult('Please select a JPG, PNG or WebP photo.'); return; }
    setReceiptLoading(true); setReceiptResult('');
    try {
      const prepared = await image.resizeIfNeeded(file);
      const response = await api.post('/api/farm-ai/read-receipt', { imageData: prepared.data, mimeType: prepared.mimeType });
      setReceiptResult(response.data.result || 'No readable details were found. Try a clearer photo.');
    } catch (err) {
      const message = (err as { response?: { data?: { error?: string } } }).response?.data?.error || 'Could not read this receipt. Try a clearer photo.';
      setReceiptResult(message);
    } finally { setReceiptLoading(false); }
  };
  const title = active === 'Overview' ? 'Your agriculture, connected.' : active;
  return (
    <div className="shell">
      <aside className="sidebar">
        <div className="brand">
          <div className="brand-mark">
            {logoFailed ? <span className="brand-fallback">TAJIR</span> : <img src="/resources/tajir-afriqon-logo.png" alt="Official TAJIR AFRIQON emblem" onError={() => setLogoFailed(true)} />}
          </div>
          <div>
            <strong>
              TAJIR <em>AFRIQON</em>
            </strong>
            <small>FARM • TRADE • GROW</small>
          </div>
        </div>
        <div className="side-label">WORKSPACE</div>
        {tabs.map(t => (
          <button
            key={t.name}
            className={'nav-item ' + (active === t.name ? 'selected' : '')}
            onClick={() => {
              setActive(t.name);
              setNotice('');
            }}
          >
            <t.icon size={18} />
            <span>{t.name}</span>
            {active === t.name && <i />}
          </button>
        ))}
        <div className="sidebar-bottom">
          <div className="support">
            <CircleHelp size={18} />
            <span>
              <b>Need a hand?</b>
              <small>Contact TAJIR support</small>
            </span>
          </div>
          <small className="version">TAJIR AFRIQON • Preview workspace</small>
        </div>
      </aside>
      <main className="main">
        <header className="topbar">
          <div className="mobile-brand">
            <img src="/resources/favicon.png" alt="" onError={event => { event.currentTarget.style.display = 'none'; }} /> TAJIR AFRIQON
          </div>
          <div className="crumb">
            Workspace <ChevronRight size={14} /> <b>{active}</b>
          </div>
          <div className="top-actions">
            <button className="primary" onClick={() => setActive('Accounts & Branches')}>
              {currentAccount ? currentAccount.fullName : 'Sign in / Account'}
            </button>
            <button className="icon-btn" aria-label="Notifications">
              <Bell size={18} />
            </button>
            <div className="avatar">TA</div>
          </div>
        </header>
        <div className="content">
          <section className="welcome">
            <div>
              <div className="eyebrow">
                <span className="pulse" /> AGRICULTURE, WITHOUT BOUNDARIES
              </div>
              <h1>{title}</h1>
              <p>
                {active === 'Overview'
                  ? 'One place to trade produce, book machinery, manage farms and grow with better information.'
                  : sectionDescription(active)}
              </p>
            </div>
            <div className="welcome-art">
              <div className="sun" />
              <div className="field f1" />
              <div className="field f2" />
              <div className="field f3" />
              <Sprout className="art-sprout" size={66} />
            </div>
          </section>
          {notice && (
            <div className="notice">
              <CheckCircle2 size={17} />
              {notice}
              <button onClick={() => setNotice('')}>
                <X size={16} />
              </button>
            </div>
          )}
          {active === 'Overview' && (
            <>
              <div className="stats">
                <Stat
                  icon={Package}
                  label="Marketplace listings"
                  value={String(products.length)}
                  detail="Across trade categories"
                />
                <Stat
                  icon={Tractor}
                  label="Tractor requests"
                  value={String(jobs.length)}
                  detail="Service requests in preview"
                />
                <Stat
                  icon={Leaf}
                  label="Farm records"
                  value="04"
                  detail="Sample farm activities"
                />
                <Stat
                  icon={Wallet}
                  label="Business tools"
                  value="Ready"
                  detail="Track sales and costs"
                />
              </div>
              <div className="section-head">
                <div>
                  <span className="eyebrow">YOUR DAILY FIELD DESK</span>
                  <h2>What would you like to do?</h2>
                </div>
              </div>
              <div className="action-grid">
                {[
                  {
                    name: 'Buy or sell produce',
                    desc: 'Cereals, inputs and farm supplies',
                    icon: Store,
                    tab: 'Marketplace' as Tab,
                    cls: 'ochre',
                  },
                  {
                    name: 'Book a tractor',
                    desc: 'Plough, harrow, spray and transport',
                    icon: Tractor,
                    tab: 'Tractor Services' as Tab,
                    cls: 'green',
                  },
                  {
                    name: 'Manage a farm',
                    desc: 'Activities, costs and crop progress',
                    icon: ClipboardList,
                    tab: 'Farm Management' as Tab,
                    cls: 'sage',
                  },
                  {
                    name: 'Explore harvest',
                    desc: 'Yield, sales and seasonal planning',
                    icon: Wheat,
                    tab: 'Harvest' as Tab,
                    cls: 'gold',
                  },
                ].map(a => (
                  <button
                    className="action-card"
                    key={a.name}
                    onClick={() => setActive(a.tab)}
                  >
                    <div className={'action-icon ' + a.cls}>
                      <a.icon size={23} />
                    </div>
                    <div>
                      <b>{a.name}</b>
                      <small>{a.desc}</small>
                    </div>
                    <ArrowUpRight size={18} />
                  </button>
                ))}
              </div>
              <div className="two-col">
                <Panel
                  title="Recent tractor requests"
                  action="View all"
                  onAction={() => setActive('Tractor Services')}
                >
                  {jobs.slice(0, 2).map((j, i) => (
                    <div className="list-row" key={i}>
                      <div className="mini-icon">
                        <Tractor size={18} />
                      </div>
                      <div className="row-main">
                        <b>
                          {j.service} • {j.acres} acres
                        </b>
                        <small>
                          <MapPin size={12} /> {j.location}
                        </small>
                      </div>
                      <span className="status">{j.status}</span>
                    </div>
                  ))}
                </Panel>
                <Panel
                  title="Marketplace highlights"
                  action="Open market"
                  onAction={() => setActive('Marketplace')}
                >
                  {products.slice(0, 2).map((p, i) => (
                    <div className="list-row" key={i}>
                      <div className="mini-icon">
                        <Wheat size={18} />
                      </div>
                      <div className="row-main">
                        <b>{p.name}</b>
                        <small>{p.seller}</small>
                      </div>
                      <strong className="price">{money(p.price)}</strong>
                    </div>
                  ))}
                </Panel>
              </div>
            </>
          )}
          {active === 'Marketplace' && (
            <>
              <div className="toolbar">
                <div className="search">
                  <Search size={17} />
                  <input
                    value={search}
                    onChange={e => setSearch(e.target.value)}
                    placeholder="Search maize, beans, fertilizer..."
                  />
                </div>
                <button
                  className="primary"
                  onClick={() => setShowProduct(true)}
                >
                  <Plus size={17} /> Add product
                </button>
              </div>
              <div className="product-grid">
                {filteredProducts.map((p, i) => (
                  <article className="product-card" key={p.name + i}>
                    <div className="product-visual">
                      <span>{p.category}</span>
                      <Wheat size={48} />
                    </div>
                    <div className="product-info">
                      <small>{p.seller}</small>
                      <h3>{p.name}</h3>
                      <strong>
                        {money(p.price)} <small>/ {p.unit}</small>
                      </strong>
                      <div className="product-foot">
                        <span>{p.stock}</span>
                        <button
                          onClick={() =>
                            setNotice(
                              'Enquiry started for ' +
                                p.name +
                                '. Connect messaging to contact the seller.'
                            )
                          }
                        >
                          Enquire <ArrowUpRight size={14} />
                        </button>
                      </div>
                    </div>
                  </article>
                ))}
              </div>
            </>
          )}
          {active === 'Tractor Services' && (
            <>
              <div className="service-banner">
                <div>
                  <span className="eyebrow">FIELD SERVICES</span>
                  <h2>Get the right machine for your land.</h2>
                  <p>
                    Choose a service, share your acreage and preferred date.
                    Match with a tractor owner in your area.
                  </p>
                  <button className="primary" onClick={() => setShowJob(true)}>
                    <Plus size={17} /> Request a service
                  </button>
                </div>
                <div className="tractor-art">
                  <Tractor size={90} />
                </div>
              </div>
              <div className="section-head">
                <div>
                  <span className="eyebrow">BOOKINGS</span>
                  <h2>Your service requests</h2>
                </div>
              </div>
              <div className="table-wrap">
                <table>
                  <thead>
                    <tr>
                      <th>Service</th>
                      <th>Location</th>
                      <th>Land size</th>
                      <th>Preferred date</th>
                      <th>Status</th>
                    </tr>
                  </thead>
                  <tbody>
                    {jobs.map((j, i) => (
                      <tr key={i}>
                        <td>
                          <b>{j.service}</b>
                        </td>
                        <td>{j.location}</td>
                        <td>{j.acres} acres</td>
                        <td>{j.date}</td>
                        <td>
                          <span className="status">{j.status}</span>
                        </td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
              <p className="hint">
                Land measurement and live tractor matching require location and
                mapping services to be connected before production use.
              </p>
            </>
          )}
          {active === 'Farm Management' && (
            <>
              <div className="stats">
                <Stat
                  icon={MapPin}
                  label="Registered farms"
                  value="02"
                  detail="Sample farm profiles"
                />
                <Stat
                  icon={CalendarDays}
                  label="Activities due"
                  value="03"
                  detail="Review your crop calendar"
                />
                <Stat
                  icon={Wallet}
                  label="Recorded expenses"
                  value="KSh 21,700"
                  detail="Illustrative sample total"
                />
                <Stat
                  icon={Sprout}
                  label="Active crops"
                  value="Maize"
                  detail="Sample crop record"
                />
              </div>
              <div className="two-col">
                <Panel title="Farm activity planner">
                  <div className="activity">
                    <span className="activity-dot" />
                  </div>
                  <div className="list-row">
                    <div className="mini-icon">
                      <Sprout size={18} />
                    </div>
                    <div className="row-main">
                      <b>Land preparation</b>
                      <small>Maize • Ntulelei farm</small>
                    </div>
                    <span className="status">Planned</span>
                  </div>
                  <div className="list-row">
                    <div className="mini-icon">
                      <CalendarDays size={18} />
                    </div>
                    <div className="row-main">
                      <b>Planting window</b>
                      <small>Confirm with local conditions</small>
                    </div>
                  </div>
                </Panel>
                <Panel title="Farm record essentials">
                  <div className="check-line">
                    <CheckCircle2 /> Farm location and size
                  </div>
                  <div className="check-line">
                    <CheckCircle2 /> Crop and planting date
                  </div>
                  <div className="check-line">
                    <CheckCircle2 /> Inputs, labour and machinery costs
                  </div>
                  <div className="check-line">
                    <CheckCircle2 /> Harvest weight, sales and profit/loss
                  </div>
                </Panel>
              </div>
            </>
          )}
          {active === 'Harvest' && (
            <div className="two-col">
              <Panel title="Harvest register">
                <div className="harvest-number">
                  Record each harvest as it happens.
                </div>
                <p>
                  Capture crop, harvested quantity, bag weight, quality, buyer,
                  sale price and date. Keep estimates separate from confirmed
                  sales.
                </p>
                <button
                  className="secondary"
                  onClick={() =>
                    setNotice(
                      'Harvest entry form is planned for the connected farm-record workflow.'
                    )
                  }
                >
                  Add harvest record <Plus size={15} />
                </button>
              </Panel>
              <Panel title="Yield & revenue view">
                <div className="yield-row">
                  <span>Maize</span>
                  <b>10–25 bags</b>
                </div>
                <div className="yield-row">
                  <span>Illustrative sale price</span>
                  <b>KSh 2,800–3,500 / bag</b>
                </div>
                <div className="yield-note">
                  Planning figures only. Replace with measured farm results and
                  current buyer prices.
                </div>
              </Panel>
            </div>
          )}
          {active === 'Farm AI' && (
            <div className="farm-ai-grid">
              <Panel title="Ask TAJIR Farm AI about a farm problem">
                <p className="hint">Ask about maize, beans, livestock, soil, pests, diseases, fertilizer, planting, rainfall or farm costs. The assistant may ask follow-up questions to understand your farm before advising.</p>
                <div className="farm-chat" aria-live="polite">
                  {farmChat.length === 0 && <div className="farm-chat-empty"><Sprout size={28}/><b>What is happening on your farm?</b><span>Example: My maize leaves are turning yellow. What could be the cause?</span></div>}
                  {farmChat.map((message, index) => <div className={'farm-message ' + message.role} key={index}><small>{message.role === 'user' ? 'You' : 'TAJIR Farm AI'}</small><p>{message.content}</p></div>)}
                  {farmAiLoading && <div className="farm-message assistant"><small>TAJIR Farm AI</small><p>Thinking about your farm question…</p></div>}
                </div>
                <form className="farm-ask-form" onSubmit={askFarmAi}>
                  <textarea value={farmQuestion} onChange={e => setFarmQuestion(e.target.value)} placeholder="Describe the crop, symptoms and when they started…" rows={3} maxLength={2000}/>
                  <button className="primary full" type="submit" disabled={farmAiLoading || farmQuestion.trim().length < 5}>{farmAiLoading ? 'Preparing advice…' : 'Ask farm question'}</button>
                </form>
                <p className="hint">For better guidance, mention your village/county, crop, crop age, symptoms, affected area and recent rain or chemicals used. AI advice is a starting point, not a confirmed diagnosis.</p>
              </Panel>
              <Panel title="Read farm receipts and expenses">
                <p>Take or choose a clear photo of a farm receipt or supplier invoice. AI will read visible items, quantities and totals so you can check the expense details.</p>
                <label className="upload"><Camera size={20}/> {receiptLoading ? 'Reading receipt…' : 'Take or choose receipt photo'}<input type="file" accept="image/jpeg,image/png,image/webp" capture="environment" disabled={receiptLoading} onChange={e => readFarmReceipt(e.target.files?.[0])}/></label>
                {receiptLoading && <p className="hint">Reading the receipt. Please wait…</p>}
                {receiptResult && <div className="receipt-result"><b>Receipt reading — please verify before recording</b><pre>{receiptResult}</pre></div>}
              </Panel>
            </div>
          )}
          {active === 'Research & Advisory' && (
            <div className="research-grid">
              <div className="research-feature">
                <FlaskConical size={30} />
                <span className="eyebrow">TAJIR RESEARCH CENTRE</span>
                <h2>Evidence for better farm decisions.</h2>
                <p>
                  Research, market intelligence, farm economics, practical
                  trials and farmer education in one knowledge hub.
                </p>
              </div>
              <div className="research-list">
                <Panel title="Research themes">
                  <div className="check-line">
                    <CheckCircle2 /> Agribusiness economics & markets
                  </div>
                  <div className="check-line">
                    <CheckCircle2 /> Crop production & farm management
                  </div>
                  <div className="check-line">
                    <CheckCircle2 /> Agricultural risk & insurance
                  </div>
                  <div className="check-line">
                    <CheckCircle2 /> Farmer training and field trials
                  </div>
                </Panel>
                <div className="notice soft">
                  Research outputs should show source, date, location and
                  whether a result is verified, estimated or still under trial.
                </div>
              </div>
            </div>
          )}
          {active === 'Risk & Insurance' && (
            <div className="two-col">
              <Panel title="Farm risk checklist">
                <div className="check-line">
                  <ShieldCheck /> Weather and drought exposure
                </div>
                <div className="check-line">
                  <ShieldCheck /> Pest and disease monitoring
                </div>
                <div className="check-line">
                  <ShieldCheck /> Input and market-price risk
                </div>
                <div className="check-line">
                  <ShieldCheck /> Farm records for insurance claims
                </div>
              </Panel>
              <Panel title="Advisory pathway">
                <p>
                  Build a farm profile, document crop activities and losses,
                  then review suitable risk-management or insurance options with
                  a qualified provider.
                </p>
                <button
                  className="secondary"
                  onClick={() =>
                    setNotice(
                      'A risk assessment workflow can be connected in the next implementation stage.'
                    )
                  }
                >
                  Start assessment <ChevronRight size={15} />
                </button>
              </Panel>
            </div>
          )}
          {active === 'Messages' && (
            <div className="two-col">
              <Panel title="Your conversations">
                <div className="list-row">
                  <div className="mini-icon">
                    <MessageCircle />
                  </div>
                  <div className="row-main">
                    <b>TAJIR Support</b>
                    <small>Questions about orders and services</small>
                  </div>
                  <span className="status">Contact</span>
                </div>
                <div className="list-row">
                  <div className="mini-icon">
                    <Tractor />
                  </div>
                  <div className="row-main">
                    <b>Tractor owner</b>
                    <small>Booking coordination</small>
                  </div>
                </div>
                <div className="list-row">
                  <div className="mini-icon">
                    <Store />
                  </div>
                  <div className="row-main">
                    <b>Seller / supplier</b>
                    <small>Product enquiries</small>
                  </div>
                </div>
              </Panel>
              <Panel title="Share a photo">
                <p>
                  Photo sharing is intended for product condition, farm issues,
                  repair requests and service evidence.
                </p>
                <label className="upload">
                  <Camera size={20} /> Choose a photo
                  <input
                    type="file"
                    accept="image/*"
                    capture="environment"
                    onChange={e =>
                      setNotice(
                        e.target.files?.[0]
                          ? 'Selected ' +
                              e.target.files[0].name +
                              '. Secure message upload is not connected yet.'
                          : ''
                      )
                    }
                  />
                </label>
              </Panel>
            </div>
          )}
          {active === 'Accounts & Branches' && (
            <>
              <Panel title={currentAccount ? 'Your TAJIR account' : authMode === 'login' ? 'Sign in to TAJIR' : 'Create your TAJIR account'}>
                {currentAccount ? (
                  <div className="account-summary">
                    <div className="notice soft"><ShieldCheck size={18} /> Signed in as <b>{currentAccount.fullName}</b> · {currentAccount.role} · {currentAccount.phone}</div>
                    <button className="primary" onClick={() => { setCurrentAccount(null); setAuthMessage('You have signed out.'); setAuthMode('login'); }}>Sign out</button>
                  </div>
                ) : (
                  <form className="auth-form" onSubmit={submitAuth}>
                    {authMode === 'register' && <>
                      <label>Full name as shown on National ID<input required value={authName} onChange={e => setAuthName(e.target.value)} placeholder="Enter your full name" /></label>
                      <label>National ID number<input required inputMode="numeric" pattern="[0-9]{6,10}" value={authNationalId} onChange={e => setAuthNationalId(e.target.value)} placeholder="National ID number" /></label>
                      <label>Account type<select value={authRole} onChange={e => setAuthRole(e.target.value)}><option>Client / Farmer</option><option>Client Seller</option><option>Worker</option><option>Tractor Owner</option><option>Driver</option><option>Mechanic</option><option>Auto-spares Owner</option></select></label>
                    </>}
                    <label>Kenyan mobile number<input required type="tel" value={authPhone} onChange={e => setAuthPhone(e.target.value)} placeholder="07XXXXXXXX or +2547XXXXXXXX" /></label>
                    <label>Four-digit PIN<input required inputMode="numeric" type="password" maxLength={4} minLength={4} pattern="[0-9]{4}" value={authPin} onChange={e => setAuthPin(e.target.value.replace(/\D/g, '').slice(0, 4))} placeholder="••••" /></label>
                    <button className="primary full" type="submit" disabled={authLoading}>{authLoading ? 'Please wait…' : authMode === 'login' ? 'Sign in' : 'Create account'}</button>
                    <button className="text-button" type="button" onClick={() => { setAuthMode(authMode === 'login' ? 'register' : 'login'); setAuthMessage(''); }}> {authMode === 'login' ? 'New to TAJIR? Create an account' : 'Already registered? Sign in'} </button>
                    <p className="hint">Use the same number and four-digit PIN you registered in this AppDeploy version. Accounts from older TAJIR APKs or other app builds are stored separately and are not automatically transferred. No SMS OTP is sent. If you are new here, create an account first. For a forgotten PIN, contact TAJIR for identity-checked recovery.</p>
                  </form>
                )}
                {authMessage && <div className="notice" role="status">{authMessage}</div>}
              </Panel>
              <Panel title="Branch operations">
                <p>Branch stock, approved price limits, stock transfers, cash/M-Pesa/bank records, expenses and director oversight.</p>
              </Panel>
            </>
          )}
          <footer>
            <span>© 2026 TAJIR AFRIQON</span>
            <span>Connecting markets. Empowering farmers.</span>
          </footer>
        </div>
      </main>
      {(showProduct || showJob) && (
        <div
          className="modal-backdrop"
          onClick={() => {
            setShowProduct(false);
            setShowJob(false);
          }}
        >
          <div className="modal" onClick={e => e.stopPropagation()}>
            <button
              className="modal-close"
              onClick={() => {
                setShowProduct(false);
                setShowJob(false);
              }}
            >
              <X size={18} />
            </button>
            <span className="eyebrow">
              {showProduct ? 'MARKETPLACE' : 'TRACTOR SERVICES'}
            </span>
            <h2>{showProduct ? 'List a product' : 'Request farm machinery'}</h2>
            {showProduct ? (
              <>
                <label>
                  Product name
                  <input
                    value={productName}
                    onChange={e => setProductName(e.target.value)}
                    placeholder="e.g. Dry maize"
                  />
                </label>
                <label>
                  Price (KSh)
                  <input
                    type="number"
                    value={productPrice}
                    onChange={e => setProductPrice(e.target.value)}
                    placeholder="Enter price"
                  />
                </label>
                <button className="primary full" onClick={addProduct}>
                  Add listing
                </button>
              </>
            ) : (
              <>
                <label>
                  Service
                  <select
                    value={jobService}
                    onChange={e => setJobService(e.target.value)}
                  >
                    {[
                      'Ploughing',
                      'Harrowing',
                      'Tilling',
                      'Spraying',
                      'Transport',
                    ].map(x => (
                      <option key={x}>{x}</option>
                    ))}
                  </select>
                </label>
                <label>
                  Farm size (acres)
                  <input
                    type="number"
                    min="0.1"
                    step="0.1"
                    value={jobAcres}
                    onChange={e => setJobAcres(e.target.value)}
                  />
                </label>
                <label>
                  Farm area
                  <input defaultValue="Narok County" />
                </label>
                <label>
                  Preferred date
                  <input type="date" />
                </label>
                <button className="primary full" onClick={addJob}>
                  Submit request
                </button>
              </>
            )}
          </div>
        </div>
      )}
    </div>
  );
}
function sectionDescription(tab: Tab) {
  const d: Record<Tab, string> = {
    Overview: '',
    Marketplace:
      'Buy and sell agricultural produce, inputs and supplies through TAJIR stores and approved partners.',
    'Tractor Services':
      'Book machinery for land preparation, spraying and transport, with clear job details.',
    'Farm Management':
      'Keep farm profiles, crop activities, input use, labour, machinery costs and field records.',
    Harvest:
      'Record harvest quantities, quality, buyers, sales and farm performance.',
    'Research & Advisory':
      'Practical agricultural research, local market intelligence and evidence-based farmer guidance.',
    'Risk & Insurance':
      'Understand farm risks, document evidence and explore appropriate risk-management support.',
    'Farm AI': 'Ask agricultural questions, get follow-up guidance and read farm expense receipts.',
    Messages:
      'Coordinate with TAJIR, buyers, sellers, tractor owners, mechanics and suppliers.',
    'Accounts & Branches':
      'A central view of roles, branch operations and business oversight.',
  };
  return d[tab];
}
function Stat({
  icon: Icon,
  label,
  value,
  detail,
}: {
  icon: typeof Sprout;
  label: string;
  value: string;
  detail: string;
}) {
  return (
    <div className="stat">
      <div className="stat-icon">
        <Icon size={19} />
      </div>
      <div>
        <small>{label}</small>
        <strong>{value}</strong>
        <span>{detail}</span>
      </div>
    </div>
  );
}
function Panel({
  title,
  action,
  onAction,
  children,
}: {
  title: string;
  action?: string;
  onAction?: () => void;
  children: React.ReactNode;
}) {
  return (
    <section className="panel">
      <div className="panel-head">
        <h3>{title}</h3>
        {action && (
          <button onClick={onAction}>
            {action}
            <ArrowUpRight size={14} />
          </button>
        )}
      </div>
      {children}
    </section>
  );
}
export default App;
