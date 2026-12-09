FROM eclipse-temurin:21-jdk

ENV LIFERAY_HOME=/opt/liferay
ENV CATALINA_HOME=/opt/liferay/tomcat

COPY extracted/liferay-dxp/ /opt/liferay/
COPY drivers/postgresql-42.7.3.jar /opt/liferay/tomcat/lib/
COPY portal-ext.properties /opt/liferay/portal-ext.properties

RUN mkdir -p /opt/liferay/data /opt/liferay/logs /opt/liferay/tomcat/logs && \
    chmod +x /opt/liferay/tomcat/bin/*.sh

EXPOSE 8080

WORKDIR /opt/liferay/tomcat/bin
CMD ["./catalina.sh", "run"]
