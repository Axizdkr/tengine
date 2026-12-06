## Breaking change: config directory (since 3.2.0)

Starting with Tengine 3.2.0, the classic nginx layout is gone:

|            | Old (nginx-style)            | New (3.2.0, this image)        |
|------------|------------------------------|--------------------------------|
| Config dir | `/etc/nginx/`                | `/etc/tengine/`                |
| Main conf  | `/etc/nginx/nginx.conf`      | `/etc/tengine/tengine.conf`    |
| Snippets   | `/etc/nginx/conf.d/`         | `/etc/tengine/conf.d/`         |
| Binary     | `/usr/local/nginx/sbin/nginx`| `/usr/sbin/tengine`            |
| Modules    | —                            | `/usr/lib/tengine/modules/`    |

If you mount your own config, update the volume paths and the entry file
name. Dynamic modules (`xslt`, `image_filter`, `geoip`, `stream_geoip`)
must be enabled explicitly via `load_module` directives in the config —
see the Dockerfile comments for details.

# Simple docker image of Tengine web server based on Alpine #
***

- [more about Tengine](http://tengine.taobao.org)
- [docs](http://tengine.taobao.org/documentation.html)

in this image added [Upstream check module](http://tengine.taobao.org/document/http_upstream_check.html)

to start just type something like that:
```
docker exec -it -d -v example.com.conf:/etc/tengine/conf.d/example.com.conf \
    -p "80:80" -p 443:443 axizdkr/tengine
```
or if you want rewrite nginx.conf you can type something like that:

```
docker exec -it -d -v example.com.conf:/etc/tengine/conf.d/example.com.conf \
    -v nginx.conf:/etc/tengine/nginx.conf \
    -p "80:80" -p 443:443 axizdkr/tengine
```

[example of conf see on github](https://github.com/Axizdkr/tengine)

