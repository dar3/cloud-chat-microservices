
FROM mcr.microsoft.com/dotnet/sdk:10.0 AS build
WORKDIR /src


COPY ["ChatService.csproj", "./"]
RUN dotnet restore "./ChatService.csproj"


COPY . .
RUN dotnet build "ChatService.csproj" -c Release -o /app/build
RUN dotnet publish "ChatService.csproj" -c Release -o /app/publish

FROM mcr.microsoft.com/dotnet/aspnet:10.0 AS final
WORKDIR /app


ENV ASPNETCORE_URLS=http://+:8080
EXPOSE 8080

COPY --from=build /app/publish .

ENTRYPOINT ["dotnet", "ChatService.dll"]