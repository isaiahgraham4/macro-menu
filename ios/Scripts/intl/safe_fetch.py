"""Opening addresses that come from a restaurant's own page or API: https only, on the hosts the fetch script names, and the
same check on every redirect (the pattern of us/tacobell-us-scrape.py's allowed()). Nothing else is opened: no http, file:,
ftp:, data: or other hosts, and no user name or odd port in the address.

    import safe_fetch
    HOSTS = {'www.example.com', '.cdn.example.net'}     # a leading dot allows that domain's subdomains
    with safe_fetch.urlopen(req, HOSTS, timeout=60) as r: ...
"""
import pathlib
import urllib.error
import urllib.parse
import urllib.request


def allowed(url, hosts):
    u = urllib.parse.urlsplit(url)
    host = (u.hostname or '').lower()
    try:
        port = u.port
    except ValueError:
        return False
    return (u.scheme == 'https' and u.username is None and u.password is None and port in (None, 443)
            and any(host == h or (h.startswith('.') and host.endswith(h)) for h in hosts))


class _Redirects(urllib.request.HTTPRedirectHandler):
    def __init__(self, hosts):
        super().__init__()
        self.hosts = hosts

    def redirect_request(self, req, fp, code, msg, headers, newurl):
        newurl = urllib.parse.urljoin(req.full_url, newurl)
        if not allowed(newurl, self.hosts):
            raise ValueError(f'{req.full_url} redirected to an address that is not allowed: {newurl!r}')
        return super().redirect_request(req, fp, code, msg, headers, newurl)


def urlopen(req, hosts, timeout=60):
    """urllib.request.urlopen for an address taken from a page: ValueError unless it (and every redirect) is https on `hosts`."""
    url = req.full_url if isinstance(req, urllib.request.Request) else req
    if not allowed(url, hosts):
        raise ValueError(f'address not allowed: {url!r}')
    opener = urllib.request.OpenerDirector()
    for handler in (urllib.request.HTTPSHandler(), _Redirects(hosts), urllib.request.HTTPErrorProcessor(),
                    urllib.request.HTTPDefaultErrorHandler()):
        opener.add_handler(handler)
    r = opener.open(req, timeout=timeout)
    if not allowed(r.geturl(), hosts):
        r.close()
        raise ValueError(f'{url} ended at an address that is not allowed: {r.geturl()!r}')
    return r


def pdf_path(folder, url):
    """Where to save a downloaded PDF: the address's own file name, decoded, as one plain name inside `folder`."""
    name = urllib.parse.unquote(urllib.parse.urlsplit(url).path.rsplit('/', 1)[-1])
    if name in ('', '.', '..') or '/' in name or '\\' in name or '\x00' in name or name != pathlib.PurePath(name).name \
            or not name.lower().endswith('.pdf'):
        raise ValueError(f'unexpected PDF file name in {url!r}')
    folder = pathlib.Path(folder).resolve()
    path = (folder / name).resolve()
    if path.parent != folder:
        raise ValueError(f'PDF path {path} is outside {folder}')
    return path
