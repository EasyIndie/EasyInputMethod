const player = document.querySelector('.player');
const films = [...document.querySelectorAll('.films a')];
const video = player.querySelector('video');

function showFilm(link, direct) {
  player.querySelector('h2').textContent = link.querySelector('span').textContent;
  video.src = link.href;
  player.showModal();
  if (direct) video.preload = 'metadata';
  else video.play().catch(() => {}); // Keep native controls if playback requires a gesture.
}

function openLinkedFilm() {
  const link = films.find(item => '#' + item.id === location.hash);
  if (!link) return;
  if (!player.showModal) return location.replace(link.href);
  history.replaceState(null, '', location.pathname + location.search);
  link.focus({ preventScroll: true });
  showFilm(link, true);
}

for (const link of films) {
  link.addEventListener('click', event => {
    if (!player.showModal || event.ctrlKey || event.metaKey || event.altKey || event.shiftKey) return;
    event.preventDefault();
    showFilm(link, false);
  });
}
player.addEventListener('close', () => {
  video.pause();
  video.removeAttribute('src');
  video.load();
});
player.addEventListener('click', event => {
  if (event.target === player) player.close();
});
window.addEventListener('hashchange', openLinkedFilm);
openLinkedFilm();
