import urllib.request, time
urls = []
urls.append("[kuziampmbltqdqkqyrlb.supabase.co](https://kuziampmbltqdqkqyrlb.supabase.co/rest/v1/)")
urls.append("[roboscrap-backend-l9t8.onrender.com](https://roboscrap-backend-l9t8.onrender.com/)")
urls.append("[status.supabase.com](https://status.supabase.com)")
for u in urls:
    t = time.time()
    try:
        r = urllib.request.urlopen(u, timeout=25)
        d = round(time.time()-t, 1)
        print("OK", r.status, str(d)+"s", u)
    except Exception as e:
        d = round(time.time()-t, 1)
        print("FALHA", str(d)+"s", type(e).__name__, u)
