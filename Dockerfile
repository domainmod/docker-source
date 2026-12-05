FROM php:8.5.12-apache
# Changing BASE_REFRESH (build-and-push.sh sets it from the month and base-refresh-count) rebuilds every layer
ARG BASE_REFRESH
ENV CUSER=domainmod
ENV LOCALE1="en_CA.UTF-8"
ENV LOCALE2="en_US.UTF-8"
ENV LOCALE3="de_DE.UTF-8"
ENV LOCALE4="es_ES.UTF-8"
ENV LOCALE5="fr_FR.UTF-8"
ENV LOCALE6="it_IT.UTF-8"
ENV LOCALE7="nl_NL.UTF-8"
ENV LOCALE8="pl_PL.UTF-8"
ENV LOCALE9="pt_PT.UTF-8"
ENV LOCALE10="ru_RU.UTF-8"
ENV LOCALE11="ar_SA.UTF-8"
ENV LOCALE12="bn_BD UTF-8"
ENV LOCALE13="zh_CN.UTF-8"
ENV LOCALE14="zh_TW.UTF-8"
ENV LOCALE15="hi_IN UTF-8"
ENV LOCALE16="id_ID.UTF-8"
ENV LOCALE17="ja_JP.UTF-8"
ENV LOCALE18="ko_KR.UTF-8"
ENV LOCALE19="mr_IN UTF-8"
ENV LOCALE20="fa_IR UTF-8"
ENV LOCALE21="pt_BR.UTF-8"
ENV LOCALE22="ta_IN UTF-8"
ENV LOCALE23="te_IN UTF-8"
ENV LOCALE24="tr_TR.UTF-8"
ENV LOCALE25="ur_PK UTF-8"
ENV LOCALE26="vi_VN UTF-8"
ENV PGID=1000
ENV PUID=1000
# Apache runs as the same user as the cron job and the app's files (DomainMOD 4.27.0 and later need the web server and
# cron.php to both write to temp/), not the base image's www-data
ENV APACHE_RUN_USER=domainmod
ENV APACHE_RUN_GROUP=domainmod
# Tells DomainMOD's Upgrade page (4.27.0 and later) that it's running in the official image, so it shows the Docker steps
ENV DOMAINMOD_INSTALL_TYPE=docker
# AcceptFilter none: Apache's Linux default (TCP_DEFER_ACCEPT) holds a new connection back until data arrives. When a
# reverse proxy sends a TCP keepalive probe on a spare connection that hasn't carried a request yet, its first request
# can then wait up to about 30 seconds. The base image enables mod_reqtimeout, which still closes a new connection that
# doesn't send its request headers in time.
RUN echo "Base refresh: ${BASE_REFRESH}" \
    && echo "ServerName localhost" >> /etc/apache2/apache2.conf \
    && echo "AcceptFilter http none" >> /etc/apache2/apache2.conf \
    && echo "AcceptFilter https none" >> /etc/apache2/apache2.conf \
    && groupadd --gid "${PGID}" -r $CUSER && useradd -u "${PUID}" -r -g $CUSER -d /usr/src/$CUSER -s /sbin/nologin -c "Docker Image User" $CUSER \
    && apt-get update \
    && apt-get install -y \
       cron \
       curl \
       gettext \
       libxml2 \
       locales \
       tzdata \
    && docker-php-ext-install \
       gettext \
       mysqli \
       pdo_mysql \
    && apt-get clean -y \
    && rm -Rf /var/lib/apt/lists/*
RUN sed -i -e "s/# $LOCALE1/$LOCALE1/" /etc/locale.gen \
    && sed -i -e "s/# $LOCALE2/$LOCALE2/" /etc/locale.gen \
    && sed -i -e "s/# $LOCALE3/$LOCALE3/" /etc/locale.gen \
    && sed -i -e "s/# $LOCALE4/$LOCALE4/" /etc/locale.gen \
    && sed -i -e "s/# $LOCALE5/$LOCALE5/" /etc/locale.gen \
    && sed -i -e "s/# $LOCALE6/$LOCALE6/" /etc/locale.gen \
    && sed -i -e "s/# $LOCALE7/$LOCALE7/" /etc/locale.gen \
    && sed -i -e "s/# $LOCALE8/$LOCALE8/" /etc/locale.gen \
    && sed -i -e "s/# $LOCALE9/$LOCALE9/" /etc/locale.gen \
    && sed -i -e "s/# $LOCALE10/$LOCALE10/" /etc/locale.gen \
    && sed -i -e "s/# $LOCALE11/$LOCALE11/" /etc/locale.gen \
    && sed -i -e "s/# $LOCALE12/$LOCALE12/" /etc/locale.gen \
    && sed -i -e "s/# $LOCALE13/$LOCALE13/" /etc/locale.gen \
    && sed -i -e "s/# $LOCALE14/$LOCALE14/" /etc/locale.gen \
    && sed -i -e "s/# $LOCALE15/$LOCALE15/" /etc/locale.gen \
    && sed -i -e "s/# $LOCALE16/$LOCALE16/" /etc/locale.gen \
    && sed -i -e "s/# $LOCALE17/$LOCALE17/" /etc/locale.gen \
    && sed -i -e "s/# $LOCALE18/$LOCALE18/" /etc/locale.gen \
    && sed -i -e "s/# $LOCALE19/$LOCALE19/" /etc/locale.gen \
    && sed -i -e "s/# $LOCALE20/$LOCALE20/" /etc/locale.gen \
    && sed -i -e "s/# $LOCALE21/$LOCALE21/" /etc/locale.gen \
    && sed -i -e "s/# $LOCALE22/$LOCALE22/" /etc/locale.gen \
    && sed -i -e "s/# $LOCALE23/$LOCALE23/" /etc/locale.gen \
    && sed -i -e "s/# $LOCALE24/$LOCALE24/" /etc/locale.gen \
    && sed -i -e "s/# $LOCALE25/$LOCALE25/" /etc/locale.gen \
    && sed -i -e "s/# $LOCALE26/$LOCALE26/" /etc/locale.gen \
    && locale-gen \
    && echo "LANG=$LOCALE1" > /etc/default/locale
ENV LANG=$LOCALE1
ENV LC_ALL=$LOCALE1
COPY cron /etc/cron.d/cron
COPY entrypoint.sh /usr/local/bin
COPY php.ini /usr/local/etc/php/php.ini
COPY source/ /var/www/new_version/
RUN chmod 0644 /etc/cron.d/cron \
    && mkdir -p /var/log/cron \
    && chmod +x /usr/local/bin/entrypoint.sh
# Set per build, so they come after every RUN and never invalidate the cached layers above
ARG COMMIT_ID
ARG BUILD_DATE
ARG SOFTWARE_VERSION
LABEL org.opencontainers.image.authors='greg@domainmod.org, greg@chetcuti.com' \
      org.opencontainers.image.created="$BUILD_DATE" \
      org.opencontainers.image.description='DomainMOD is a free, open source, self-hosted manager for your domains, hosting, and SSL certificates, with renewal reminders and cost reports' \
      org.opencontainers.image.documentation='https://domainmod.org/docker/' \
      org.opencontainers.image.licenses='GPLv3' \
      org.opencontainers.image.revision="$COMMIT_ID" \
      org.opencontainers.image.source='https://domainmod.org/docker-source/' \
      org.opencontainers.image.title='DomainMOD' \
      org.opencontainers.image.url='https://domainmod.org/docker/' \
      org.opencontainers.image.vendor='DomainMOD, Greg Chetcuti' \
      org.opencontainers.image.version="$SOFTWARE_VERSION"
# manifest.php (DomainMOD 4.26.0 and later) runs PHP but needs no database or sign-in, so a database outage doesn't
# mark the app unhealthy. It answers 404 until the entrypoint has written config.inc.php, which the start period covers.
HEALTHCHECK --interval=30s --timeout=5s --start-period=60s --retries=3 \
    CMD curl -fsS --noproxy '*' -o /dev/null http://localhost/manifest.php || exit 1
EXPOSE 80
ENTRYPOINT ["bash", "entrypoint.sh"]
CMD ["/usr/sbin/apache2ctl", "-D", "FOREGROUND"]

