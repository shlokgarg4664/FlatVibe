import { createClient } from 'https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2.45.4/+esm';
// Project Settings > API. Only the anon/publishable key belongs here, never the service_role key.
const sb = createClient('YOUR_PROJECT_URL', 'YOUR_ANON_KEY');
const run = async q => { const { data, error } = await q; if (error) throw error; return data; };
const uid = async () => (await sb.auth.getUser()).data.user.id;

export const signIn = email => run(sb.auth.signInWithOtp({ email, options: { emailRedirectTo: location.href } }));
export const signOut = () => sb.auth.signOut();
export const saveProfile = async p => run(sb.from('profiles').upsert({ ...p, id: await uid() }));

export async function discover(city) {
  const me = await uid();
  const seen = (await run(sb.from('swipes').select('target'))).map(s => s.target);
  let q = sb.from('profiles').select('*').eq('city', city).neq('id', me).limit(30);
  if (seen.length) q = q.not('id', 'in', `(${seen.join(',')})`);
  return run(q);
}
export const swipe = async (target, action) => run(sb.from('swipes').upsert({ swiper: await uid(), target, action }));
export const matches = () => run(sb.from('matches').select('id, a:profiles!matches_a_fkey(*), b:profiles!matches_b_fkey(*)'));

export const messages = id => run(sb.from('messages').select('*').eq('match_id', id).order('created_at'));
export const send = (match_id, body) => run(sb.from('messages').insert({ match_id, body }));
export const onMessage = (id, cb) => sb.channel('chat-' + id)
  .on('postgres_changes', { event: 'INSERT', schema: 'public', table: 'messages', filter: `match_id=eq.${id}` }, e => cb(e.new))
  .subscribe();

export const proposeMeetup = m => run(sb.from('meetups').insert(m));
export const answerMeetup = (id, status) => run(sb.from('meetups').update({ status }).eq('id', id));
export const listings = () => run(sb.from('listings').select('*'));
export const addListing = l => run(sb.from('listings').insert(l));
export const block = blocked => run(sb.from('blocks').insert({ blocked }));
export const report = (reported, reason) => run(sb.from('reports').insert({ reported, reason }));
export const deleteAccount = () => run(sb.rpc('delete_me'));
