// Settings
const RESIDENTS_FILE = 'residents.json';

// When true, Instagram profiles try to load their avatar through unavatar.io.
// The local image from the JSON is used when it fails (anonymous limit: 25 requests/day per visitor IP).
const USE_INSTAGRAM_AVATARS = true;

const gallery = document.getElementById('gallery');

loadResidents();

async function loadResidents() {
	try {
		const response = await fetch(RESIDENTS_FILE, { cache: 'no-cache' });
		const data = await response.json();
		data.residents.forEach(resident => gallery.appendChild(createCell(resident)));
	} catch (error) {
		console.error('Unable to load ' + RESIDENTS_FILE, error);
	}
}

function createCell(resident) {
	const item = document.createElement('li');

	const link = document.createElement('a');
	link.className = 'resident';
	link.href = resident.url;
	link.target = '_blank';
	link.rel = 'noopener';

	const avatar = document.createElement('span');
	avatar.className = 'resident-avatar';
	setAvatar(avatar, resident);

	const name = document.createElement('span');
	name.className = 'resident-name';
	name.textContent = resident.name;

	link.append(avatar, name);
	item.appendChild(link);
	return item;
}

// Tries each image source in order, then falls back to the first letter of the name
function setAvatar(container, resident) {
	const sources = [];
	const username = getInstagramUsername(resident.url);
	if (USE_INSTAGRAM_AVATARS && username)
		sources.push('https://unavatar.io/instagram/' + encodeURIComponent(username) + '?fallback=false');
	if (resident.image)
		sources.push(resident.image);

	const img = document.createElement('img');
	img.alt = '';
	img.loading = 'lazy';
	img.referrerPolicy = 'no-referrer';

	let index = 0;
	img.onerror = () => {
		index++;
		if (index < sources.length) {
			img.src = sources[index];
		} else {
			img.remove();
			container.textContent = resident.name.charAt(0).toUpperCase();
		}
	};

	if (sources.length === 0) {
		container.textContent = resident.name.charAt(0).toUpperCase();
		return;
	}

	img.src = sources[0];
	container.appendChild(img);
}

function getInstagramUsername(url) {
	try {
		const parsed = new URL(url);
		if (!parsed.hostname.endsWith('instagram.com'))
			return null;
		return parsed.pathname.split('/').filter(Boolean)[0] || null;
	} catch {
		return null;
	}
}
